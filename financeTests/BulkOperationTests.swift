//
//  BulkOperationTests.swift
//  financeTests
//
//  钉住「改」动词那条链路的**代码侧**：批量选取判据、Plan 预览 == 落库、
//  单事务回滚、撤销的逐笔写回语义、幂等、规模上限，以及受约束抽取的那几道闸门。
//
//  ⛔ **零 `import FoundationModels`**（三处碑文明令，五门要求 0 skipped）——
//     模型那一跳（`LedgerEditExtractor`）不在这里测，它在 `scripts/ailab` 的 P8。
//     这里测的全是「模型交完活之后」的东西，而那恰好是整条链路里**会改错账**的那一半。
//
//  ⭐ 六组读者，每组各挡一类静默失败：
//  ① **预览 == 落库**：卡上说 N 笔就得真的动 N 笔。判据一分家就是「说改 12 笔、
//     实际改了 9 笔」，而剩下那 3 笔的去向用户永远看不到（本仓第四次立这块碑）。
//  ② **查 == 改**：同一句筛选条件下，查动词数出来的笔数与改动词命中的笔数必须相等 ——
//     两条路共用 `LedgerRowMatcher` 就是为了让这一条在结构上成立。
//  ③ **单事务 + 回滚**：整批要么全落、要么一笔不落。
//  ④ **撤销**：逐笔写回**各自的**旧分类（⛔ 不是统一写回一个），且不许冲掉用户
//     在撤销之前自己又改过的那几笔。
//  ⑤ **幂等**：同一个请求跑两次，第二次命中 0 笔、一个字节不写。
//  ⑥ **闸门**（纯函数）：零筛选维度必须拒绝、`delete` 带目标分类必须拒绝、
//     商户自由格不许被灌进整句话。⭐ 这一组的失败方向与查动词**相反** ——
//     那边少过滤只是答宽一点，这边少过滤就是多改几百笔账。
//

import Testing
import Foundation
import SwiftData
@testable import finance

// MARK: - 脚手架

@MainActor
private func makeManager() throws -> TransactionManager {
    let schema = Schema(versionedSchema: StreetSchemaV1.self)
    let container = try ModelContainer(
        for: schema,
        configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    return TransactionManager(context: ModelContext(container))
}

private func local(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date {
    Calendar.current.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
}

/// 「现在」= 2026-08-17，于是「上期」（自然月档）= 2026 年 7 月。
private let now = local(2026, 8, 17)

/// 一份跨 3 个自然月的样本账本：7 月有 3 笔 Tesco（两种拼写）+ 1 笔 Lidl，
/// 8 月有 1 笔 Tesco。⚠️ 全部 `allowDuplicate: true`（幂等守卫会吞掉同商户同额同日的第二笔）。
@MainActor
@discardableResult
private func seedLedger(_ m: TransactionManager) throws -> [Transaction] {
    var out: [Transaction] = []
    func add(_ amount: Double, _ merchant: String, _ category: String, _ date: Date,
             _ currency: String = "GBP") throws {
        out.append(try m.save(amount: amount, currency: currency, merchant: merchant,
                              date: date, category: category, allowDuplicate: true).transaction)
    }
    // 2026-07（上一个自然月）
    try add(40, "Tesco", "Groceries", local(2026, 7, 3))
    try add(12, "TESCO STORES 3421", "Dining", local(2026, 7, 9))
    try add(25, "Tesco Express", "Groceries", local(2026, 7, 15))
    try add(60, "Lidl Berlin", "Groceries", local(2026, 7, 22), "EUR")
    // 2026-08（本月）
    try add(150, "Tesco", "Groceries", local(2026, 8, 9))
    return out
}

/// 「上个月所有 Tesco 改成日用」的那份请求。
private func tescoLastMonth(_ action: LedgerEditAction = .recategorize,
                            target: String? = "Household") -> LedgerEditRequest {
    LedgerEditRequest(action: action, period: .lastCalendarMonth,
                      merchant: "Tesco", targetCategory: action == .delete ? nil : target)
}

// MARK: - ① 预览 == 落库

@MainActor
struct BulkOperationTests {

    @Test("本轮的门面句：上个月所有 Tesco → 3 笔（两种拼写一起收），且不越到 8 月")
    func previewPicksTheRightRows() throws {
        let m = try makeManager()
        try seedLedger(m)
        let plan = try #require(m.bulkEditPlan(tescoLastMonth(), now: now))
        #expect(plan.matchedCount == 3)
        #expect(plan.targetCategory == "Household")
        // 子串匹配把三种拼写一起收进来 —— 卡上必须点名（这是唯一能看见误伤的地方）。
        #expect(Set(plan.merchants) == ["Tesco", "TESCO STORES 3421", "Tesco Express"])
        // 样本行按日期倒序取前 3。
        #expect(plan.samples.count == 3)
        #expect(plan.samples.first?.date == local(2026, 7, 15))
    }

    /// ⭐⭐ **这一组是本文件存在的全部理由。**
    @Test("Plan 的数字 == 落库真的动了的行数（同一份判据，⛔ 不许两边各算一遍）")
    func planCountEqualsLandedCount() throws {
        let m = try makeManager()
        try seedLedger(m)
        let request = tescoLastMonth()
        let preview = try #require(m.bulkEditPlan(request, now: now))
        let landed = try m.applyBulkEdit(request, now: now)

        #expect(landed.plan.matchedCount == preview.matchedCount)
        #expect(landed.payload.matchedCount == preview.matchedCount)
        // 库里数一遍：7 月的三笔 Tesco 都成了 Household，8 月那笔一个字没动。
        let july = m.rangeTransactions(from: local(2026, 7, 1), to: local(2026, 8, 1))
        #expect(july.filter { $0.category == "Household" }.count == 3)
        let august = m.rangeTransactions(from: local(2026, 8, 1), to: local(2026, 9, 1))
        #expect(august.allSatisfy { $0.category == "Groceries" })
        // 落地分类必须真的进了分类表（否则它在选择器里根本不存在）。
        #expect(m.getAllCategoryNames().contains("Household"))
    }

    @Test("批量删除：命中的删干净、没命中的一笔不动")
    func bulkDeleteRemovesOnlyMatches() throws {
        let m = try makeManager()
        try seedLedger(m)
        let request = tescoLastMonth(.delete)
        let preview = try #require(m.bulkEditPlan(request, now: now))
        #expect(preview.matchedCount == 3)
        // 删除档不给撤销（卡上明说），且恒二次确认。
        #expect(preview.undoableCount == 0)
        #expect(preview.needsSecondConfirmation)
        #expect(preview.targetCategory == nil)

        // ⚠️ 删除档必须递回用户看过的那份预览（B077 N-AA1，碑在 `applyBulkEdit` 的 `confirmedPlan`）。
        let landed = try m.applyBulkEdit(request, now: now, confirmedPlan: preview)
        #expect(landed.plan.matchedCount == 3)
        #expect(landed.payload.restore.isEmpty)
        #expect(landed.payload.canUndo == false)

        let all = m.rangeTransactions(from: .distantPast, to: .distantFuture)
        #expect(all.count == 2)   // 7 月的 Lidl + 8 月的 Tesco
        #expect(Set(all.map(\.merchant)) == ["Lidl Berlin", "Tesco"])
    }

    // MARK: - ② 查 == 改

    /// ⭐ 「上个月在 Tesco 花了多少」与「上个月所有 Tesco 改成日用」问的是**同一批账**。
    /// 两条路各写一份过滤，用户就会看到两个对不上的数 —— 共用 `LedgerRowMatcher`
    /// 是为了让这一条在结构上成立，这条测试是它的读者。
    @Test("查动词数出来的笔数 == 改动词命中的笔数（共用同一份三维判据）")
    func queryCountMatchesEditCount() throws {
        let m = try makeManager()
        try seedLedger(m)
        let query = LedgerQuery(aggregate: .count, period: .lastCalendarMonth, merchant: "Tesco")
        guard case .answer(let answer) = LedgerQueryEngine(manager: m, startDay: 1).run(query, now: now),
              case .count(let counted) = answer.content else {
            Issue.record("查动词没有给出一个笔数")
            return
        }
        let plan = try #require(m.bulkEditPlan(tescoLastMonth(), now: now))
        #expect(counted == plan.matchedCount)
        #expect(counted == 3)
    }

    // MARK: - ③ 单事务

    @Test("空命中 = 什么都不做：0 笔时连分类行都不建")
    func zeroMatchesWritesNothing() throws {
        let m = try makeManager()
        try seedLedger(m)
        var request = tescoLastMonth()
        request.merchant = "Waitrose"      // 库里没有这家店
        let plan = try #require(m.bulkEditPlan(request, now: now))
        #expect(plan.matchedCount == 0)
        #expect(plan.changesNothing)

        let landed = try m.applyBulkEdit(request, now: now)
        #expect(landed.plan.matchedCount == 0)
        // ⭐ 一笔都没命中时**连落地分类都不建** —— 0 笔就该是「什么都没发生」。
        #expect(!m.getAllCategoryNames().contains("Household"))
    }

    @Test("目标分类立不住（空 / 哨兵）时 Plan 返回 nil —— ⛔ 不是「0 笔」")
    func invalidTargetYieldsNoPlan() throws {
        let m = try makeManager()
        try seedLedger(m)
        var request = tescoLastMonth()
        request.targetCategory = "   "
        #expect(m.bulkEditPlan(request, now: now) == nil)
        request.targetCategory = "Uncategorized"
        #expect(m.bulkEditPlan(request, now: now) == nil)
        request.targetCategory = nil
        #expect(m.bulkEditPlan(request, now: now) == nil)
    }

    @Test("大小写折叠：目标写 household，落地沿用库里已有的 Household")
    func targetFoldsToExistingSpelling() throws {
        let m = try makeManager()
        try seedLedger(m)
        _ = try m.createCategory(named: "Household")
        var request = tescoLastMonth()
        request.targetCategory = "household"
        let plan = try #require(m.bulkEditPlan(request, now: now))
        #expect(plan.targetCategory == "Household")
        _ = try m.applyBulkEdit(request, now: now)
        // ⛔ 别让批量制造出 "Household"/"household" 并存行。
        #expect(m.getAllCategoryNames().filter { $0.lowercased() == "household" }.count == 1)
    }

    // MARK: - ④ 撤销：逐笔写回

    /// ⭐ 三笔账里有两笔原来是 Groceries、一笔是 Dining。撤销必须把它们
    /// **各自**写回去 —— ⛔ 不是统一写回一个「主流分类」。
    @Test("撤销逐笔写回各自的旧分类（Groceries×2 + Dining×1，不是三笔一个样）")
    func undoRestoresEachRowsOwnCategory() throws {
        let m = try makeManager()
        try seedLedger(m)
        let request = tescoLastMonth()
        let landed = try m.applyBulkEdit(request, now: now)
        #expect(landed.payload.restore.count == 3)
        #expect(landed.payload.canUndo)

        let restorePlan = try #require(m.bulkRestorePlan(landed.payload))
        #expect(restorePlan.recordedCount == 3)
        #expect(restorePlan.matchedCount == 3)
        #expect(!restorePlan.isPartial)

        let applied = try m.applyBulkRestore(landed.payload)
        #expect(applied.matchedCount == 3)

        let july = m.rangeTransactions(from: local(2026, 7, 1), to: local(2026, 8, 1))
        let byMerchant = Dictionary(uniqueKeysWithValues: july.map { ($0.merchant, $0.category) })
        #expect(byMerchant["Tesco"] == "Groceries")
        #expect(byMerchant["Tesco Express"] == "Groceries")
        #expect(byMerchant["TESCO STORES 3421"] == "Dining")
        #expect(byMerchant["Lidl Berlin"] == "Groceries")   // 从头到尾没被碰过
    }

    /// 撤销 ⛔ 不许冲掉用户在撤销之前**自己又改过**的那几笔 —— 那是他后来的明确表态。
    @Test("撤销只认「还归在落地分类」的行；用户又改过的那一笔保持原样，且卡上如实说少了几笔")
    func undoSkipsRowsTheUserChangedSince() throws {
        let m = try makeManager()
        try seedLedger(m)
        let landed = try m.applyBulkEdit(tescoLastMonth(), now: now)

        // 用户后来把其中一笔手动改成了 Dining。
        let july = m.rangeTransactions(from: local(2026, 7, 1), to: local(2026, 8, 1))
        let victim = try #require(july.first { $0.merchant == "Tesco Express" })
        _ = try m.updateCategory(for: victim, to: "Dining", rememberRule: false)

        let plan = try #require(m.bulkRestorePlan(landed.payload))
        #expect(plan.recordedCount == 3)
        #expect(plan.matchedCount == 2)
        #expect(plan.isPartial)          // ⭐ 卡上必须如实说这个差额

        _ = try m.applyBulkRestore(landed.payload)
        let after = m.rangeTransactions(from: local(2026, 7, 1), to: local(2026, 8, 1))
        let byMerchant = Dictionary(uniqueKeysWithValues: after.map { ($0.merchant, $0.category) })
        #expect(byMerchant["Tesco Express"] == "Dining")   // 用户的表态保住了
        #expect(byMerchant["Tesco"] == "Groceries")
        #expect(byMerchant["TESCO STORES 3421"] == "Dining")
    }

    /// ⭐⭐ **这条测试是模拟器实跑换来的**（2026-08-18 R-E）。
    /// 上面那几条撤销测试全都拿**内存里的 payload** 直接还原，于是它们看不见
    /// `AssistantActionLog` 那一趟 JSON：`dateEncodingStrategy = .iso8601`
    /// **把亚秒精度截掉**，而 `restoreMatches` 当时用的是 `date ==`。
    /// 真机上的现象是撤销卡当场说「那批账已经不在原来的分类里了」，而它们明明就在 ——
    /// 一次完全静默、单测全绿的失败。⛔ 别把这条测试改成直接传 payload。
    @Test("新流水精确保留亚秒，实际批量撤销仍找回原来的每笔")
    func undoSurvivesTheActionLogRoundTrip() throws {
        try undoAfterActionLogRoundTrip(legacyISO: false)
    }

    @Test("旧ISO流水独立夹具：已截亚秒的批量分类凭据仍按原有契约撤销")
    func undoSurvivesLegacyISOActionLog() throws {
        try undoAfterActionLogRoundTrip(legacyISO: true)
    }

    private func undoAfterActionLogRoundTrip(legacyISO: Bool) throws {
        let suiteName = "bulk-roundtrip-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let m = try makeManager()
        try seedLedger(m)
        // ⚠️ 播种用的日期是整秒的，亚秒差要自己造出来 —— 真机上它来自 `Date()`。
        for txn in m.rangeTransactions(from: .distantPast, to: .distantFuture) {
            txn.date = txn.date.addingTimeInterval(0.437)
        }

        let landed = try m.applyBulkEdit(tescoLastMonth(), now: now)
        #expect(landed.payload.restore.count == 3)

        // 新流水必须精确往返；旧ISO由独立夹具重现，不能靠新写入继续丢精度来证明兼容。
        let record = AssistantActionRecord(key: AssistantActionRecord.bulkEditKey,
                                           changes: [], undo: nil, bulk: landed.payload)
        AssistantActionLog.append(record, defaults)
        if legacyISO {
            let oldEncoder = JSONEncoder()
            oldEncoder.dateEncodingStrategy = .iso8601
            let oldData = try oldEncoder.encode([record])
            defaults.set(String(decoding: oldData, as: UTF8.self), forKey: AssistantActionLog.storageKey)
        }
        let restored = try #require(AssistantActionLog.records(defaults).first?.bulk)
        if legacyISO {
            #expect(restored != landed.payload) // 只有历史夹具已丢精度，维持既有bulk撤销契约。
        } else {
            #expect(restored == landed.payload)
        }

        let plan = try #require(m.bulkRestorePlan(restored))
        #expect(plan.matchedCount == 3)
        #expect(!plan.isPartial)
        #expect(try m.applyBulkRestore(restored).matchedCount == 3)

        let july = m.rangeTransactions(from: local(2026, 7, 1), to: local(2026, 8, 1))
        let byMerchant = Dictionary(uniqueKeysWithValues: july.map { ($0.merchant, $0.category) })
        #expect(byMerchant["TESCO STORES 3421"] == "Dining")
        #expect(byMerchant["Tesco"] == "Groceries")
    }

    @Test("删除档不给撤销：payload 里一条还原凭据都没有")
    func deleteCarriesNoUndo() throws {
        let m = try makeManager()
        try seedLedger(m)
        let request = tescoLastMonth(.delete)
        let preview = try #require(m.bulkEditPlan(request, now: now))
        let landed = try m.applyBulkEdit(request, now: now, confirmedPlan: preview)
        #expect(landed.payload.restore.isEmpty)
        #expect(m.bulkRestorePlan(landed.payload) == nil)
    }

    /// ⭐⭐ B077 N-AA1（2026-10-15）：删除档**不带用户看过的那份预览**一律拒绝、一行都不删。
    /// 改前 `confirmedPlan` 可选：不传时删除集合 = 落库那一刻重筛的全部结果（不受预览约束），
    /// 唯一的生产调用点恰好一直传着它 —— 这条读者把那条口头约定换成落库侧的闸。
    /// 三种「没有一份对得上的预览」各拒一次：不传 / 递了别的请求的预览 / 预览里没有 id 名单。
    @Test("删除档不带确认过的预览 ⇒ 抛 invalidRequest、零写入（B077 N-AA1）")
    func deleteWithoutConfirmedPlanIsRefusedAndWritesNothing() throws {
        let m = try makeManager()
        try seedLedger(m)
        let request = tescoLastMonth(.delete)
        #expect(throws: BulkLedgerRefusal.invalidRequest) {
            try m.applyBulkEdit(request, now: now)
        }
        var other = request
        other.merchant = "Lidl"
        let otherPlan = try #require(m.bulkEditPlan(other, now: now))
        #expect(throws: BulkLedgerRefusal.invalidRequest) {
            try m.applyBulkEdit(request, now: now, confirmedPlan: otherPlan)
        }
        var anonymous = try #require(m.bulkEditPlan(request, now: now))
        anonymous.approvedEntryIDs = nil
        #expect(throws: BulkLedgerRefusal.invalidRequest) {
            try m.applyBulkEdit(request, now: now, confirmedPlan: anonymous)
        }
        // 三次拒绝之后账本一笔没少、context 里没有挂着的改动。
        #expect(m.rangeTransactions(from: .distantPast, to: .distantFuture).count == 5)
        #expect(!m.context.hasChanges)
    }

    // MARK: - ⑤ 幂等

    /// 同一个请求跑两次：第二次筛出来是空的（那三笔已经**就是**目标分类了），
    /// 于是一个字节都不写 —— 与 `CategoryRenamePlan.changesNothing` 同一条不变量。
    @Test("幂等：同一个请求应用两次，第二次 0 笔")
    func applyingTwiceIsIdempotent() throws {
        let m = try makeManager()
        try seedLedger(m)
        let request = tescoLastMonth()
        let first = try m.applyBulkEdit(request, now: now)
        #expect(first.plan.matchedCount == 3)

        let secondPreview = try #require(m.bulkEditPlan(request, now: now))
        #expect(secondPreview.matchedCount == 0)
        let second = try m.applyBulkEdit(request, now: now)
        #expect(second.plan.matchedCount == 0)
        #expect(second.payload.restore.isEmpty)

        // 库里还是那 3 笔 Household，⛔ 没有被写第二遍或多出行来。
        let july = m.rangeTransactions(from: local(2026, 7, 1), to: local(2026, 8, 1))
        #expect(july.filter { $0.category == "Household" }.count == 3)
    }

    // MARK: - ⑥ 规模上限与截断

    @Test("规模上限：≤500 不提示、>500 提示；>200 的改分类不给撤销且升级成二次确认")
    func safetyCapAndUndoCap() throws {
        let m = try makeManager()
        // 260 笔同商户同分类的账（跨过 undoCap=200，没跨 safetyCap=500）。
        for i in 0..<260 {
            _ = try m.save(amount: Double(i + 1), currency: "GBP", merchant: "Tesco",
                           date: local(2026, 7, 1 + i % 28), category: "Groceries",
                           allowDuplicate: true)
        }
        let plan = try #require(m.bulkEditPlan(tescoLastMonth(), now: now))
        #expect(plan.matchedCount == 260)
        #expect(!plan.exceedsSafetyCap)              // 260 ≤ 500
        #expect(plan.undoTruncated)                  // 260 > 200
        #expect(plan.undoableCount == 0)
        #expect(plan.needsSecondConfirmation)        // ⭐ 撤销给不了 → 升级成问第二次
        // 卡上只印前 3 笔样本、商户名最多 5 个。
        #expect(plan.samples.count == BulkEditLimits.sampleCount)
        #expect(plan.merchants.count <= BulkEditLimits.merchantCap)

        let landed = try m.applyBulkEdit(tescoLastMonth(), now: now)
        #expect(landed.payload.truncated)
        #expect(landed.payload.restore.isEmpty)
        #expect(landed.payload.canUndo == false)
    }

    @Test("命中 ≤200 的改分类：给撤销、不升级二次确认")
    func smallBatchStaysUndoable() throws {
        let m = try makeManager()
        try seedLedger(m)
        let plan = try #require(m.bulkEditPlan(tescoLastMonth(), now: now))
        #expect(plan.undoableCount == 3)
        #expect(!plan.undoTruncated)
        #expect(!plan.needsSecondConfirmation)
        #expect(!plan.exceedsSafetyCap)
    }

    // MARK: - 商户去重与溢出

    @Test("商户名去重、保序、超过 5 家时报「还有 N 家」")
    func merchantListIsCappedAndCounted() throws {
        let m = try makeManager()
        for i in 0..<8 {
            _ = try m.save(amount: 10, currency: "GBP", merchant: "Shop \(i)",
                           date: local(2026, 7, 5), category: "Groceries", allowDuplicate: true)
        }
        var request = LedgerEditRequest(action: .recategorize, period: .lastCalendarMonth,
                                        merchant: "Shop", targetCategory: "Household")
        request.isExplicitlyEverything = false
        let plan = try #require(m.bulkEditPlan(request, now: now))
        #expect(plan.matchedCount == 8)
        #expect(plan.merchants.count == BulkEditLimits.merchantCap)
        #expect(plan.merchantOverflow == 3)
    }

    // MARK: - 英文单复数（首屏可见的那一族）

    @Test("1 entry / 0 entries / 37 entries —— ⛔ 不是「1 entries」")
    func englishPluralOnEntryCount() {
        #expect(AssistantActionRecord.entryCountEN(1) == "1 entry")
        #expect(AssistantActionRecord.entryCountEN(0) == "0 entries")
        #expect(AssistantActionRecord.entryCountEN(37) == "37 entries")
    }

    // MARK: - 流水载荷的往返

    /// 旧版本写下的日志里没有 `bulk` 这一格 —— ⛔ 别让它把用户全部历史一起弄丢。
    // MARK: 全表删除护栏（2026-09-01 波 1 · B1-01）
    //
    // ⭐⭐ 蓝图收波判据①：「删 3 笔 Tesco」与「删全部」**不再是同一句话同一颗按钮**。
    //   下面四条钉的正是那句话的每一半。

    @Test("全表档判据：不可撤销 + 零筛选维 ⇒ isWholeLedger；有商户维的删除不是全表档")
    func wholeLedgerJudgeSeparatesTheTwoSentences() throws {
        let manager = try makeManager()
        try seedLedger(manager)

        // ①「清空账本」：`.delete` + 零筛选维 + 用户自己说了「所有账」。
        let everything = LedgerEditRequest(action: .delete, period: .allTime,
                                           isExplicitlyEverything: true)
        let wholePlan = try #require(manager.bulkEditPlan(everything, now: now))
        #expect(wholePlan.isWholeLedger, "「清空账本」没被判成全表档")
        #expect(wholePlan.matchedCount == 5)

        // ②「上个月所有 Tesco 删掉」：同样不可撤销，但**有商户维** ⇒ ⛔ 不是全表档。
        let scoped = tescoLastMonth(.delete)
        let scopedPlan = try #require(manager.bulkEditPlan(scoped, now: now))
        #expect(!scopedPlan.isWholeLedger, "有商户维的删除被误判成了全表档")
        #expect(scopedPlan.matchedCount == 3)

        // ③ **可撤销的零筛选维不是全表档**：判据的前半截是「不可撤销」——
        //    ⛔ 别退化成「只看 hasScope」（那会把一次可撤销的批量改分类也拖进打字确认）。
        let recategorizeAll = LedgerEditRequest(action: .recategorize, period: .allTime,
                                                targetCategory: "Household",
                                                isExplicitlyEverything: true)
        let recategorizePlan = try #require(manager.bulkEditPlan(recategorizeAll, now: now))
        #expect(!recategorizePlan.isWholeLedger)
    }

    /// ⭐ 跨度是全表档唯一的证据（⛔ 三行样本对 5000 笔是伪证据）——
    /// 它必须是**命中里真的最早/最晚**那两天。
    @Test("全表档带得出跨度：最早 7-03、最晚 8-09")
    func wholeLedgerCarriesItsSpan() throws {
        let manager = try makeManager()
        try seedLedger(manager)
        let plan = try #require(manager.bulkEditPlan(
            LedgerEditRequest(action: .delete, period: .allTime, isExplicitlyEverything: true),
            now: now))
        #expect(plan.earliest == local(2026, 7, 3))
        #expect(plan.latest == local(2026, 8, 9))
        // 有筛选维那一档同样带跨度（它只是不印而已）——⛔ 别让这两格变成「只有全表档才算」。
        let scoped = try #require(manager.bulkEditPlan(tescoLastMonth(.delete), now: now))
        #expect(scoped.earliest == local(2026, 7, 3))
        #expect(scoped.latest == local(2026, 7, 15))
    }

    /// ⭐⭐ **全表档 ≠ 全部时间**（2026-09-01 收尾修，这一支此前零覆盖 ——
    /// 上面四条 targeted 测试**全部**传 `period: .allTime`）。
    ///
    /// 本机实跑 `LedgerEditRules.resolve`（零模型）：「上个月所有的账都删掉」
    /// → `action=delete period=lastPeriod hasScope=false everything=true`，
    /// 「delete all my entries from last month」同形，「把去年所有账都删了」→ `.lastYear`。
    /// ⇒ 护栏照旧升档（判据没变），但**标题不许说「整本账」** ——
    /// 那正是这一格显形的地方：`matchedCount` 是那一段的数，而卡上原来印
    /// 「删掉账本里全部 4 笔账」，同一张卡两行之外的跨度行却说「这是上个月的全部 4 笔账」。
    @Test("全表档的两支：点了名的时段仍然升档，但⛔ 不是整本账")
    func wholeLedgerDoesNotAlwaysMeanEntireLedger() throws {
        let manager = try makeManager()
        try seedLedger(manager)

        // ①「上个月所有的账都删掉」：零筛选维 + 不可撤销 ⇒ 照旧全表档、照旧打字确认。
        let namedStretch = LedgerEditRequest(action: .delete, period: .lastCalendarMonth,
                                             isExplicitlyEverything: true)
        let stretch = try #require(manager.bulkEditPlan(namedStretch, now: now))
        #expect(stretch.isWholeLedger, "点了名的时段 + 零筛选维没被判成全表档")
        #expect(stretch.needsSecondConfirmation)
        // ……但它**不是**整本账：seedLedger 全本 5 笔，7 月只有 4 笔。
        #expect(!stretch.coversEntireLedger, "「上个月的全部账」被当成了整本账")
        #expect(stretch.matchedCount == 4)

        // ②「清空账本」才是整本账。
        let everything = LedgerEditRequest(action: .delete, period: .allTime,
                                           isExplicitlyEverything: true)
        let whole = try #require(manager.bulkEditPlan(everything, now: now))
        #expect(whole.coversEntireLedger)
        #expect(whole.matchedCount == 5)

        // ③ 有筛选维那一档两个判据都为假（⛔ 别让 `coversEntireLedger` 漏掉前半截）。
        let scoped = try #require(manager.bulkEditPlan(tescoLastMonth(.delete), now: now))
        #expect(!scoped.isWholeLedger)
        #expect(!scoped.coversEntireLedger)
    }

    /// ⭐⭐ **护栏与判据住同一层**（2026-09-01 收尾修）：`isWholeLedger` 此前的唯一读者
    /// 是视图上那颗按钮，落库函数自己不看它 —— 护栏的强度等于「以后没人再加第二个
    /// `.delete` 调用点」这条口头约定，而 App Intent 正是本仓已有的第二类入口。
    @Test("全表删除的落库侧闸：没带确认凭据一律抛，且一笔都没删")
    func wholeLedgerDeleteNeedsAConfirmationToken() throws {
        let manager = try makeManager()
        try seedLedger(manager)
        // ⚠️ `LedgerIntentError` 不是 Equatable（带关联值），所以这里逐条 `if case` 判 ——
        //    ⛔ 别退回 `#expect(throws: LedgerIntentError.self)`：那样别的错误也算过。
        // ⚠️ 默认递上那份预览（= 生产形态：`SmartSettingsView.applyBulk` 恒递 `confirmedPlan`）——
        //    钉的是「带着预览、没带打字确认」时这道闸照样挡。
        // ⚠️ 不递预览也是**这一道**闸先挡（B077 aa-closing-r3 订正：这里原来写「N-AA1 之后不带预览会先撞另一道闸」，
        //    读反了 —— `applyBulkEdit` 里全表档那道闸排在 N-AA1 的预览闸**前面**，碑在那一段上）。
        //    ⇒ 下面「清空账本」那一例两种都跑一遍，把这个顺序钉住。
        func refusesWithoutToken(_ request: LedgerEditRequest, _ label: String, withPreview: Bool = true) {
            do {
                _ = try manager.applyBulkEdit(request, now: now,
                                              confirmedPlan: withPreview ? manager.bulkEditPlan(request, now: now) : nil)
                Issue.record("全表档没带凭据却落库了：\(label)")
            } catch let error as LedgerIntentError {
                guard case .wholeLedgerNotConfirmed = error else {
                    Issue.record("全表档抛的不是那道闸：\(label) → \(error)")
                    return
                }
            } catch {
                Issue.record("全表档抛了别的类型：\(label) → \(error)")
            }
        }
        refusesWithoutToken(LedgerEditRequest(action: .delete, period: .allTime,
                                              isExplicitlyEverything: true), "清空账本")
        refusesWithoutToken(LedgerEditRequest(action: .delete, period: .allTime,
                                              isExplicitlyEverything: true), "清空账本（不递预览）", withPreview: false)
        // ⭐ 抛完之后账本**一笔都没少**（⛔ 别让这道闸变成「删一半再抛」）。
        #expect(manager.rangeTransactions(from: .distantPast, to: .distantFuture).count == 5)

        // 时段那一档同样要凭据（它也是全表档）。
        refusesWithoutToken(LedgerEditRequest(action: .delete, period: .lastCalendarMonth,
                                              isExplicitlyEverything: true), "上个月全部")
        #expect(manager.rangeTransactions(from: .distantPast, to: .distantFuture).count == 5)
        // ⛔ 而普通删除（有筛选维）**不受影响**：这道闸只挡全表档。
        let scopedRequest = tescoLastMonth(.delete)
        let scoped = try manager.applyBulkEdit(scopedRequest, now: now,
                                               confirmedPlan: manager.bulkEditPlan(scopedRequest, now: now))
        #expect(scoped.plan.matchedCount == 3)
    }

    /// ⚠️ 护栏**只加一道手势，⛔ 不改变能不能做**（本轮裁定：保留 + 硬护栏）。
    @Test("护栏不禁掉全表删除：确认之后照样删干净")
    func wholeLedgerStillGoesThroughAfterConfirmation() throws {
        let manager = try makeManager()
        try seedLedger(manager)
        let request = LedgerEditRequest(action: .delete, period: .allTime,
                                        isExplicitlyEverything: true)
        let landed = try manager.applyBulkEdit(request, now: now, wholeLedgerConfirmed: true,
                                               confirmedPlan: manager.bulkEditPlan(request, now: now))
        #expect(landed.plan.matchedCount == 5)
        #expect(manager.rangeTransactions(from: .distantPast, to: .distantFuture).isEmpty)
        // 删除档照旧一条还原凭据都没有（⛔ 护栏不是「变得可撤销了」）。
        #expect(!landed.payload.canUndo)
    }

    /// ⭐ 两句话在**确认层级**上分开：全表档要打字，普通删除只要按一下。
    @Test("两句话不再是同一颗按钮：全表档另开一档确认")
    func twoSentencesTakeDifferentConfirmations() throws {
        let manager = try makeManager()
        try seedLedger(manager)
        let whole = try #require(manager.bulkEditPlan(
            LedgerEditRequest(action: .delete, period: .allTime, isExplicitlyEverything: true),
            now: now))
        let scoped = try #require(manager.bulkEditPlan(tescoLastMonth(.delete), now: now))
        // 两者都不可撤销 ⇒ 两者都要二次确认（这一格**没变**）……
        #expect(whole.needsSecondConfirmation)
        #expect(scoped.needsSecondConfirmation)
        // ……而只有全表档再升一档（`SmartSettingsView` 据此走打字确认那张 alert）。
        #expect(whole.isWholeLedger)
        #expect(!scoped.isWholeLedger)
    }

    @Test("流水 JSON 往返：带 bulk 的记录存得下读得回，缺 bulk 的旧记录照样解得出")
    func actionLogRoundTripsBulkPayload() throws {
        let defaults = UserDefaults(suiteName: "bulk-log-\(UUID().uuidString)")!
        defer { defaults.removePersistentDomain(forName: defaults.description) }

        let payload = BulkActionPayload(
            action: LedgerEditAction.recategorize.rawValue,
            matchedCount: 2, target: "Household",
            restore: [BulkRestoreEntry(merchant: "Tesco", amount: 40, currency: "GBP",
                                       date: local(2026, 7, 3), category: "Groceries")],
            truncated: false)
        AssistantActionLog.append(
            AssistantActionRecord(key: AssistantActionRecord.bulkEditKey,
                                  changes: [], undo: nil, bulk: payload), defaults)
        let back = AssistantActionLog.records(defaults)
        #expect(back.count == 1)
        #expect(back.first?.bulk == payload)
        #expect(back.first?.bulk?.canUndo == true)
        #expect(back.first?.title("zh-Hans") == "已把 2 笔账改成「Household」")

        // 旧形态（没有 bulk 那一格）。
        let legacy = #"[{"id":"\#(UUID().uuidString)","date":"2026-08-18T00:00:00Z","key":"budgetSet","changes":[]}]"#
        defaults.set(legacy, forKey: AssistantActionLog.storageKey)
        #expect(AssistantActionLog.records(defaults).count == 1)
        #expect(AssistantActionLog.records(defaults).first?.bulk == nil)
    }
}

// MARK: - ⑥ 闸门（纯函数，零模型、零库）

struct LedgerEditSchemaTests {

    private let categories = ["Groceries", "Dining", "Transport", "Household", "日用", "餐饮"]

    // MARK: 安全咽喉

    /// ⭐⭐ **本轮最该钉住的一格。** 查动词那边闸门失败 = 答宽一点（屏幕上看得见）；
    /// 改动词这边同一个失败 = **把这段时间的账全改了**。方向完全相反。
    @Test("零筛选维度 = 当场拒绝，⛔ 绝不退化成「这段时间的全部账」")
    func noScopeIsRefused() {
        let bare = LedgerEditRequest(action: .recategorize, period: .lastPeriod,
                                     targetCategory: "Household")
        #expect(LedgerEditRules.unsupported(bare) == .needsNarrowerScope)
        // 有商户 = 收窄了，放行。
        var scoped = bare
        scoped.merchant = "Tesco"
        #expect(LedgerEditRules.unsupported(scoped) == nil)
        // 只有分类也算收窄。
        var byCategory = bare
        byCategory.category = "Dining"
        #expect(LedgerEditRules.unsupported(byCategory) == nil)
        // 用户自己说了「所有账」——唯一允许零筛选维度的口子。
        var everything = bare
        everything.isExplicitlyEverything = true
        #expect(LedgerEditRules.unsupported(everything) == nil)
    }

    @Test("recategorize 没有目标分类 = 拒绝；delete 带着目标分类 = 拒绝（自相矛盾）")
    func targetConsistencyIsEnforced() {
        var noTarget = LedgerEditRequest(action: .recategorize, merchant: "Tesco")
        noTarget.targetCategory = nil
        #expect(LedgerEditRules.unsupported(noTarget) == .missingTargetCategory)

        var deleteWithTarget = LedgerEditRequest(action: .delete, merchant: "Tesco")
        deleteWithTarget.targetCategory = "Household"
        #expect(LedgerEditRules.unsupported(deleteWithTarget) == .contradictoryTarget)

        let cleanDelete = LedgerEditRequest(action: .delete, merchant: "Tesco")
        #expect(LedgerEditRules.unsupported(cleanDelete) == nil)
    }

    // MARK: 代码侧拒绝边界（零模型调用）

    @Test("拒绝词表：改金额/查重/金额区间三族各拦各的")
    func refusalMarkersFireOnTheRightFamily() {
        #expect(LedgerEditRules.refusal(for: "把那笔的金额改成 68") == .fieldEdit)
        #expect(LedgerEditRules.refusal(for: "change the amount to 68") == .fieldEdit)
        #expect(LedgerEditRules.refusal(for: "删掉重复的那几笔") == .duplicateDetection)
        #expect(LedgerEditRules.refusal(for: "delete the duplicates") == .duplicateDetection)
        // ⭐⭐ W3（审计缺口⑧）：**带得出阈值的那一半不再拒绝，它现在真的执行**。
        //    ⛔ 这两条**不许**改回 `.amountSelection` —— 那才是回归。
        #expect(LedgerEditRules.refusal(for: "把超过 100 的都删掉") == nil)
        #expect(LedgerEditRules.refusal(for: "delete everything more than 100") == nil)
        // 留在这一族里的是**说不出一个数**的句子（没有阿拉伯数字 ⇒ 阈值读不出来）。
        #expect(LedgerEditRules.refusal(for: "把超过一万的都删掉") == .amountSelection)
        #expect(LedgerEditRules.refusal(for: "delete anything above that") == .amountSelection)
    }

    @Test("正常的批量句子一条都不许被拒绝 —— 域内误拒在改动词上尤其伤")
    func normalSentencesAreNotRefused() {
        let ok = [
            "上个月所有 Tesco 改成日用",
            "把上个月在 Tesco 的账都归到日用",
            "这个月所有星巴克改成餐饮",
            "Change all my Tesco entries last month to Groceries",
            "Move everything I logged at Lidl this month into Groceries",
            "删掉这个月所有 Uber 的账",
            "delete all my Deliveroo entries from last month",
        ]
        for sentence in ok {
            #expect(LedgerEditRules.refusal(for: sentence) == nil,
                    "「\(sentence)」被误拒了")
        }
    }

    // MARK: 动作先验

    @Test("动作先验：删在前 —— 同时含「删掉」与「改成 X」的句子判成 delete，好让它被拒")
    func deleteWinsOverRecategorizeSoContradictionSurfaces() {
        #expect(LedgerEditRules.actionPrior("上个月所有 Tesco 改成日用") == .recategorize)
        #expect(LedgerEditRules.actionPrior("删掉上个月所有 Tesco") == .delete)
        #expect(LedgerEditRules.actionPrior("Change all my Tesco entries to Groceries") == .recategorize)
        #expect(LedgerEditRules.actionPrior("delete all my Uber entries") == .delete)
        // ⭐ 自相矛盾的那一句：判成 delete → `unsupported` 因目标非空而拒绝整句。
        let both = "删掉上个月的 Tesco 改成日用"
        #expect(LedgerEditRules.actionPrior(both) == .delete)
        let request = LedgerEditRules.resolve(utterance: both, raw: [:], categories: categories)
        #expect(request.action == .delete)
        #expect(request.targetCategory == "日用")
        #expect(LedgerEditRules.unsupported(request) == .contradictoryTarget)
    }

    // MARK: 「所有账」

    @Test("全量标记必须带账本单位词：「所有 Tesco」不算全量、「所有账」才算")
    func everythingNeedsALedgerNoun() {
        #expect(!LedgerEditRules.mentionsEverything("删掉上个月所有 Tesco"))
        #expect(!LedgerEditRules.mentionsEverything("所有星巴克改成餐饮"))
        #expect(LedgerEditRules.mentionsEverything("删掉所有账"))
        #expect(LedgerEditRules.mentionsEverything("delete all my entries"))
        #expect(LedgerEditRules.mentionsEverything("wipe the whole ledger"))
    }

    // MARK: 商户自由格的四道闸

    /// ⭐ P7 实测：自由 String 字段会被灌进整句话（26 句里 20 句）。
    /// 在改动词上那件事的后果是「按一整句话去匹配店名」→ 0 命中，
    /// 或者更糟 —— 闸门放过一个错的串 → 改错账。
    @Test("闸①：整句话灌进来的商户格必须被丢掉")
    func wholeSentenceIsRejected() {
        let sentence = "上个月所有 Tesco 改成日用"
        #expect(LedgerEditRules.sanitizedMerchant(sentence, in: sentence,
                                                  categories: categories) == nil)
    }

    @Test("闸②：候选里夹着动作/时段/全量标记 = 不是店名")
    func controlMarkersAreRejected() {
        let sentence = "上个月所有 Tesco 改成日用"
        #expect(LedgerEditRules.sanitizedMerchant("Tesco 改成", in: sentence,
                                                  categories: categories) == nil)
        #expect(LedgerEditRules.sanitizedMerchant("上个月所有 Tesco", in: sentence,
                                                  categories: categories) == nil)
    }

    @Test("闸③：分类名不是商户名")
    func categoryNameIsRejected() {
        let sentence = "把上个月的餐饮改成日用"
        #expect(LedgerEditRules.sanitizedMerchant("餐饮", in: sentence,
                                                  categories: categories) == nil)
    }

    /// ⭐⭐ 闸④是本轮真正的活：R-D 的表（地点介词）会把本轮的门面句整句废掉。
    @Test("闸④：范围词也算 —— 「所有 Tesco」「all my Tesco」都要放行，⛔ 别照抄 R-D 的地点介词表")
    func scopeMarkersLetTheHeadlineSentenceThrough() {
        #expect(LedgerEditRules.sanitizedMerchant("Tesco", in: "上个月所有 Tesco 改成日用",
                                                  categories: categories) == "Tesco")
        #expect(LedgerEditRules.sanitizedMerchant("Tesco", in: "把 Tesco 的账都改成日用",
                                                  categories: categories) == "Tesco")
        #expect(LedgerEditRules.sanitizedMerchant("Tesco", in: "把上个月在 Tesco 的账改成日用",
                                                  categories: categories) == "Tesco")
        #expect(LedgerEditRules.sanitizedMerchant(
            "Tesco", in: "Change all my Tesco entries last month to Groceries",
            categories: categories) == "Tesco")
        #expect(LedgerEditRules.sanitizedMerchant(
            "Uber", in: "delete the Uber entries from last month",
            categories: categories) == "Uber")
    }

    /// `Asda` 里夹着 `as`、`Autogrill` 里夹着 `to` —— 把 `targetMarkers` 收进
    /// `containsControlMarker` 会把英国最常见的几家超市从商户格里整个划掉。
    @Test("英国超市不许被两字母目标标记误伤：Asda / Autogrill 照样放行")
    func twoLetterTargetMarkersDoNotEatRealShops() {
        #expect(LedgerEditRules.sanitizedMerchant(
            "Asda", in: "delete all my Asda entries from last month",
            categories: categories) == "Asda")
        #expect(LedgerEditRules.sanitizedMerchant(
            "Autogrill", in: "change all my Autogrill entries to Dining",
            categories: categories) == "Autogrill")
    }

    @Test("纯数字与超长串不是商户名")
    func numbersAndOverlongStringsAreRejected() {
        #expect(LedgerEditRules.sanitizedMerchant("68", in: "把 68 改成日用",
                                                  categories: categories) == nil)
        let long = String(repeating: "a", count: 41)
        #expect(LedgerEditRules.sanitizedMerchant(long, in: "所有 \(long) 改成日用",
                                                  categories: categories) == nil)
    }

    // MARK: 目标分类那一格

    @Test("目标分类只认「改成 X」这类标记后面的那个词")
    func targetCategoryNeedsAMarker() {
        #expect(LedgerEditRules.targetCategoryPrior("上个月所有 Tesco 改成日用",
                                                    categories: categories) == "日用")
        #expect(LedgerEditRules.targetCategoryPrior("Change all my Tesco entries to Groceries",
                                                    categories: categories) == "Groceries")
        // 没有标记 = 没有目标（⛔ 别让 anyOf 的位置偏置替用户挑一个落点）。
        #expect(LedgerEditRules.targetCategoryPrior("删掉上个月所有 Tesco",
                                                    categories: categories) == nil)
    }

    /// ⭐ 这一条挡的是 P7 那条实测：anyOf **没有「不填」的偏置**。
    /// 一句删除请求会拿到一个凭空的 `targetCategory`，而那会把它变成「自相矛盾」被误拒。
    @Test("句子里没有「改成」时，模型给的目标分类一律丢掉")
    func modelTargetIsDroppedWithoutAMarker() {
        let request = LedgerEditRules.resolve(
            utterance: "删掉上个月所有 Tesco",
            raw: ["action": "delete", "merchant": "Tesco", "targetCategory": "Groceries"],
            categories: categories)
        #expect(request.action == .delete)
        #expect(request.targetCategory == nil)
        #expect(request.merchant == "Tesco")
        #expect(LedgerEditRules.unsupported(request) == nil)
    }

    /// 同一条纪律的另一半：筛选分类那一格也不许凭空来 ——
    /// 它会把范围**悄悄收窄**，而收窄之后「说改 3 笔」看起来完全正常。
    @Test("模型给的筛选分类必须在原话里出现过，否则丢掉")
    func modelFilterCategoryMustBeMentioned() {
        let request = LedgerEditRules.resolve(
            utterance: "上个月所有 Tesco 改成日用",
            raw: ["merchant": "Tesco", "category": "Dining", "targetCategory": "日用"],
            categories: categories)
        #expect(request.category == nil)          // 用户一个字都没提 Dining
        #expect(request.targetCategory == "日用")
        #expect(request.merchant == "Tesco")

        // 真的提了就留着。
        let mentioned = LedgerEditRules.resolve(
            utterance: "把上个月的餐饮改成日用",
            raw: [:], categories: categories)
        #expect(mentioned.category == "餐饮")
        #expect(mentioned.targetCategory == "日用")
    }

    // MARK: 合成的整句对拍

    @Test("门面句端到端（纯代码先验，零模型）：上个月所有 Tesco 改成日用")
    func headlineSentenceResolvesWithoutTheModel() {
        let request = LedgerEditRules.resolve(utterance: "上个月所有 Tesco 改成日用",
                                              raw: ["merchant": "Tesco"],
                                              categories: categories)
        #expect(request.action == .recategorize)
        #expect(request.period == .lastPeriod)
        #expect(request.merchant == "Tesco")
        #expect(request.targetCategory == "日用")
        #expect(request.category == nil)
        #expect(!request.isExplicitlyEverything)
        #expect(LedgerEditRules.unsupported(request) == nil)
    }

    @Test("「删掉所有账」：全量标记成立、时段落到全部时间、无目标分类")
    func deleteEverythingIsAllowedAndFullScope() {
        let request = LedgerEditRules.resolve(utterance: "删掉所有账", raw: [:],
                                              categories: categories)
        #expect(request.action == .delete)
        #expect(request.isExplicitlyEverything)
        #expect(request.period == .allTime)
        #expect(request.targetCategory == nil)
        #expect(LedgerEditRules.unsupported(request) == nil)
    }

    @Test("时段默认档是本期，⛔ 不是「全部时间」—— 一次没说时段的批量操作要落在最小的那一段")
    func periodDefaultsToThisPeriod() {
        let request = LedgerEditRules.resolve(utterance: "所有 Tesco 改成日用",
                                              raw: ["merchant": "Tesco"],
                                              categories: categories)
        #expect(request.period == .thisPeriod)
    }

    // MARK: 词表自检

    @Test("两张封闭词表与枚举逐位一致（改枚举不改 schema 时这里红）")
    func schemaOptionsMirrorTheEnums() {
        #expect(LedgerEditSchema.actionOptions == LedgerEditAction.allCases.map(\.rawValue))
        // ⚠️ W3：两条路共用 **`modelVocabulary`**（9 档）而不是 `allCases`（16 档）——
        //    一边给模型 16 档、一边给 9 档，等于让「上周」在查和改里落在两段时间上。
        #expect(LedgerEditSchema.periodOptions == LedgerQuerySchema.periodOptions)
        #expect(LedgerEditSchema.periodOptions == LedgerQueryPeriod.modelVocabulary.map(\.rawValue))
        // ⭐ 顺序即偏置，而这里的偏置方向是**安全**：可撤销的那一档排第一。
        #expect(LedgerEditSchema.actionOptions.first == LedgerEditAction.recategorize.rawValue)
        // 六格，且名字就是抽取要解码的那六个（R-M0 加了 `account`）。
        // ⚠️ 波 3 加的两个档（`.setSplit` / `.setTaxTag`）**一格 schema 都没加**：
        //    它们的目标值是布尔，由 `targetSplitPrior` / `targetTaxPrior` 从原话里判
        //    （⛔ 不给模型 —— 猜反一个布尔就是把一批账的状态整体翻过来）。
        #expect(LedgerEditSchema.fieldPlans.map(\.name)
                == ["action", "period", "merchant", "category", "targetCategory", "account"])
        // ⭐ 波 3：唯一不可撤销的那一档仍然在**最后**（顺序即偏置，两个新档插在它之前）。
        #expect(LedgerEditSchema.actionOptions.last == LedgerEditAction.delete.rawValue)
    }

    @Test("拒绝档穷举：每一档都说得出一句话（⛔ 没有哑档）")
    func everyRefusalIsReachableAndNamed() {
        // 十三档（R-M0 加了 missingTargetKind / missingTargetAccount；
        // 2026-09-02 波 3 加了 missingTargetSplit / missingTargetTax），
        // 2026-10-02 加跨子句拒绝与草稿/回执目标选择；2026-10-13 B095 ② 加 unreadableDeletePeriod；
        // 2026-10-19 B097 ② 加 unsupportedPeriod（删除以外的批量动作，十四档）；
        // 话术由生产 switch 穷举保证。
        #expect(LedgerEditRefusal.allCases.count == 15)
        #expect(Set(LedgerEditRefusal.allCases.map(\.rawValue)).count == 15)
        #expect(LedgerEditRefusal.allCases.contains(.crossClauseScope))
        #expect(LedgerEditRefusal.allCases.contains(.unreadableDeletePeriod))
        #expect(LedgerEditRefusal.allCases.contains(.unsupportedPeriod))
    }
}

// MARK: - ⑦ R-M0 三个新 action 的落库（2026-08-18）
//
// ⭐ 每一条都盯着与 `recategorize` **同一条不变量**：Plan 说 N 笔就真的动 N 笔、
//   同一个 Plan 应用两次第二次一个字节不写、撤销逐笔写回**各自的**旧值。
// ⚠️ 它们与上面那一族**共用**同一份筛选判据（`bulkCandidates`）——
//   ⛔ 这里不许再造一套脚手架去验「筛得对不对」，那是上面那一族的活。

@MainActor
struct BulkKindActionTests {

    /// 一本带档位的样本账：3 笔垫付（Tesco 两种拼写 + Lidl）+ 1 笔已结清的垫付。
    private func seedClaims(_ m: TransactionManager) throws {
        _ = try m.save(amount: 40, currency: "GBP", merchant: "Tesco", date: local(2026, 7, 3),
                       category: "Groceries", allowDuplicate: true,
                       entryKind: LedgerEntryKind.reimbursable.rawValue)
        _ = try m.save(amount: 12, currency: "GBP", merchant: "TESCO STORES 3421",
                       date: local(2026, 7, 9), category: "Dining", allowDuplicate: true,
                       entryKind: LedgerEntryKind.reimbursable.rawValue)
        _ = try m.save(amount: 60, currency: "EUR", merchant: "Lidl Berlin",
                       date: local(2026, 7, 22), category: "Groceries", allowDuplicate: true,
                       entryKind: LedgerEntryKind.reimbursable.rawValue)
        // 已经结清的那一笔 —— `.settle` 的幂等靠它验。
        _ = try m.save(amount: 8, currency: "GBP", merchant: "Tesco Metro",
                       date: local(2026, 7, 25), category: "Dining", allowDuplicate: true,
                       entryKind: LedgerEntryKind.reimbursable.rawValue,
                       settledAt: local(2026, 7, 30))
        // 一笔普通消费 —— 档位过滤必须把它排除在外。
        _ = try m.save(amount: 5, currency: "GBP", merchant: "Tesco Express",
                       date: local(2026, 7, 27), category: "Dining", allowDuplicate: true)
    }

    @Test("⭐ setKind：Plan 说 N 笔就真的改 N 笔，且⛔ 只碰 entryKind 那一格")
    func setKindTouchesOnlyItsOwnField() throws {
        let m = try makeManager()
        try seedClaims(m)
        let request = LedgerEditRequest(action: .setKind, period: .lastCalendarMonth,
                                        merchant: "Tesco", targetKind: .plain)
        // Tesco 三种拼写：两笔垫付 + 一笔已结清的垫付 + 一笔本来就是普通的（幂等跳过）。
        let plan = try #require(m.bulkEditPlan(request, now: now))
        #expect(plan.matchedCount == 3, "命中数不对：\(plan.matchedCount)")

        let result = try m.applyBulkEdit(request, now: now)
        #expect(result.plan.matchedCount == 3)
        let rows = m.rangeTransactions(from: .distantPast, to: .distantFuture)
        #expect(rows.filter { $0.merchant.lowercased().contains("tesco") }
                    .allSatisfy { $0.entryKind == nil }, "还有 Tesco 行带着档位")
        // ⛔ 别的格一个字都不许动（尤其是已结清那一笔的 `settledAt`）。
        let settled = try #require(rows.first { $0.merchant == "Tesco Metro" })
        #expect(settled.settledAt == local(2026, 7, 30), "setKind 顺手动了结清时刻")
        // Lidl 那笔（不在筛选里）照旧是垫付。
        #expect(rows.first { $0.merchant == "Lidl Berlin" }?.entryKind
                == LedgerEntryKind.reimbursable.rawValue)
    }

    @Test("setKind 幂等：同一个请求跑两次，第二次命中 0 笔")
    func setKindIsIdempotent() throws {
        let m = try makeManager()
        try seedClaims(m)
        let request = LedgerEditRequest(action: .setKind, period: .lastCalendarMonth,
                                        merchant: "Tesco", targetKind: .plain)
        _ = try m.applyBulkEdit(request, now: now)
        let second = try #require(m.bulkEditPlan(request, now: now))
        #expect(second.matchedCount == 0)
        #expect(second.changesNothing)
    }

    @Test("⭐ settle：整批写**同一个时刻**，已结清的不再动")
    func settleWritesOneMomentAndSkipsSettledRows() throws {
        let m = try makeManager()
        try seedClaims(m)
        let request = LedgerEditRequest(action: .settle, period: .lastCalendarMonth,
                                        merchant: "Tesco", kind: .reimbursable)
        let plan = try #require(m.bulkEditPlan(request, now: now))
        // Tesco / TESCO STORES 两笔未结清的垫付；已结清那笔与普通那笔都被排除。
        #expect(plan.matchedCount == 2, "命中数不对：\(plan.matchedCount)")

        _ = try m.applyBulkEdit(request, now: now)
        let rows = m.rangeTransactions(from: .distantPast, to: .distantFuture)
        let touched = rows.filter { ["Tesco", "TESCO STORES 3421"].contains($0.merchant) }
        #expect(touched.count == 2)
        #expect(Set(touched.compactMap(\.settledAt)).count == 1,
                "一次结清写出了多个时刻 —— 那会让任何按时刻分组的读法看到假分组")
        // 已结清那笔的时刻**一个字都没变**。
        #expect(rows.first { $0.merchant == "Tesco Metro" }?.settledAt == local(2026, 7, 30))
    }

    @Test("⭐ setAccount：改名 / 清空两条路，都走同一份判据")
    func setAccountRenamesAndClears() throws {
        let m = try makeManager()
        _ = try m.save(amount: 30, currency: "GBP", merchant: "Gym Cafe", date: local(2026, 7, 5),
                       category: "Dining", allowDuplicate: true, accountName: "健身卡")
        _ = try m.save(amount: 20, currency: "GBP", merchant: "Gym Shop", date: local(2026, 7, 8),
                       category: "Dining", allowDuplicate: true, accountName: " 健身卡 ")
        _ = try m.save(amount: 10, currency: "GBP", merchant: "Elsewhere", date: local(2026, 7, 9),
                       category: "Dining", allowDuplicate: true)

        // ⚠️ 归一化：`健身卡` 与 ` 健身卡 ` 是**同一张卡**（碑在 `LedgerKindFootprint.foldKey`）。
        let rename = LedgerEditRequest(action: .setAccount, period: .lastCalendarMonth,
                                       account: "健身卡", targetAccount: "健身年卡")
        let plan = try #require(m.bulkEditPlan(rename, now: now))
        #expect(plan.matchedCount == 2, "尾空格那一笔没被认成同一张卡")
        _ = try m.applyBulkEdit(rename, now: now)
        #expect(LedgerKindFootprint.accountNames(in: m) == ["健身年卡"])

        // 清空。
        let clear = LedgerEditRequest(action: .setAccount, period: .lastCalendarMonth,
                                      account: "健身年卡", clearsAccount: true)
        _ = try m.applyBulkEdit(clear, now: now)
        #expect(LedgerKindFootprint.accountNames(in: m).isEmpty)
    }

    @Test("⭐⭐ 撤销：三个新 action 各自逐笔写回**自己那一格**，⛔ 不碰另外两格")
    func undoWritesBackOnlyTheTouchedField() throws {
        let m = try makeManager()
        try seedClaims(m)
        let request = LedgerEditRequest(action: .setKind, period: .lastCalendarMonth,
                                        merchant: "Tesco", targetKind: .plain)
        let (_, payload) = try m.applyBulkEdit(request, now: now)
        #expect(payload.canUndo, "可撤销的动作却给不出撤销")

        let restorePlan = try #require(m.bulkRestorePlan(payload))
        #expect(restorePlan.matchedCount == 3)
        #expect(restorePlan.isPartial == false)

        _ = try m.applyBulkRestore(payload)
        let rows = m.rangeTransactions(from: .distantPast, to: .distantFuture)
        #expect(rows.first { $0.merchant == "Tesco" }?.entryKind
                == LedgerEntryKind.reimbursable.rawValue)
        // ⭐ 逐笔写回**各自的**旧值：那笔本来就是普通的行，撤销之后仍然是普通的。
        #expect(rows.first { $0.merchant == "Tesco Express" }?.entryKind == nil)
        // ⛔ 结清时刻一个字没动。
        #expect(rows.first { $0.merchant == "Tesco Metro" }?.settledAt == local(2026, 7, 30))
    }

    @Test("⭐ 撤销不许冲掉用户在这中间自己又改过的那几笔")
    func undoSkipsRowsTheUserChangedAfterwards() throws {
        let m = try makeManager()
        try seedClaims(m)
        let request = LedgerEditRequest(action: .setKind, period: .lastCalendarMonth,
                                        merchant: "Tesco", targetKind: .plain)
        let (_, payload) = try m.applyBulkEdit(request, now: now)

        // 用户自己把其中一笔改成了**第三个值**（借出）——那是他后来的明确表态。
        let rows = m.rangeTransactions(from: .distantPast, to: .distantFuture)
        try #require(rows.first { $0.merchant == "Tesco" }).entryKind =
            LedgerEntryKind.loanOut.rawValue

        let plan = try #require(m.bulkRestorePlan(payload))
        #expect(plan.recordedCount == 3)
        #expect(plan.matchedCount == 2, "撤销把用户自己改过的那一笔也算进来了")
        #expect(plan.isPartial, "记的和找到的对不上时卡上必须如实说")
        _ = try m.applyBulkRestore(payload)
        #expect(m.rangeTransactions(from: .distantPast, to: .distantFuture)
                    .first { $0.merchant == "Tesco" }?.entryKind
                == LedgerEntryKind.loanOut.rawValue, "撤销冲掉了用户后来的表态")
    }

    @Test("撤销凭据穿过 JSON 一趟仍然有效（旧记录缺三格也解得回来）")
    func restoreEntrySurvivesTheActionLogRoundTrip() throws {
        let entry = BulkRestoreEntry(merchant: "Tesco", amount: 40, currency: "GBP",
                                     date: local(2026, 7, 3), category: "Groceries",
                                     entryKind: LedgerEntryKind.reimbursable.rawValue,
                                     settledAt: nil, accountName: nil,
                                     touched: LedgerEditAction.setKind.rawValue)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let back = try decoder.decode(BulkRestoreEntry.self, from: encoder.encode(entry))
        #expect(back.entryKind == LedgerEntryKind.reimbursable.rawValue)
        #expect(back.touchedAction == .setKind)

        // ⭐⭐ **旧版本写下的记录里没有那三格** —— 缺 key 必须解得回来，
        //   ⛔ 不许让整份 JSON 解码失败把用户全部撤销历史一起弄丢。
        let legacy = Data("""
        {"merchant":"Tesco","amount":40,"currency":"GBP",\
        "date":"2026-07-03T11:00:00Z","category":"Groceries"}
        """.utf8)
        let old = try decoder.decode(BulkRestoreEntry.self, from: legacy)
        #expect(old.entryKind == nil)
        #expect(old.touched == nil, "旧记录里本来就没有这一格")
        #expect(old.touchedAction == .recategorize, "旧记录该折成一次改分类")
    }

}

// MARK: - ⑧ 金额区间（W3，审计缺口⑧）

/// ⭐⭐ 这一组钉的是「改动词的金额维」，而它是本轮**唯一一个真的放宽了范围咽喉**的地方。
/// 三条判据：① 阈值真的把范围收窄（预览 == 落库那条纪律照旧）；
/// ② 它单独就能撑起 `hasScope`（否则「把超过 500 的都标成报销」是一次误拒）；
/// ③ **查与改命中同一批账**（两条路共用 `LedgerRowMatcher` 的整个理由）。
@MainActor
struct BulkAmountRangeTests {

    @Test("阈值真的收窄：上个自然月 > 20 的只有两笔，且预览 == 落库")
    func amountRangeNarrowsTheBatch() throws {
        let m = try makeManager()
        try seedLedger(m)
        // 上个自然月（7 月）：40 / 12 / 25 GBP + 60 EUR。> 20 ⇒ 40 / 25 / 60 三笔。
        let request = LedgerEditRequest(action: .recategorize, period: .lastCalendarMonth,
                                        targetCategory: "Household",
                                        amountAbove: LedgerAmountBound(20, inclusive: false))
        #expect(request.hasScope, "金额维必须单独撑得起范围（碑在 hasScope）")
        #expect(LedgerEditRules.unsupported(request) == nil)

        let plan = try #require(m.bulkEditPlan(request, now: now))
        #expect(plan.matchedCount == 3)
        let landed = try m.applyBulkEdit(request, now: now)
        #expect(landed.plan.matchedCount == plan.matchedCount,
                "卡上说 \(plan.matchedCount) 笔，实际动了 \(landed.plan.matchedCount) 笔")
        // 12 那一笔（< 20）没被碰到。
        let untouched = m.rangeTransactions(from: local(2026, 7, 1), to: local(2026, 8, 1))
            .first { $0.amount == 12 }
        #expect(untouched?.category == "Dining")
    }

    /// ⭐ 查动词数出来的笔数 == 改动词命中的笔数（本文件纪律②，扩到金额这一维）。
    @Test("查 == 改：同一个阈值下两条路命中同一批账")
    func queryAndEditAgreeOnTheSameThreshold() throws {
        let m = try makeManager()
        try seedLedger(m)
        let bounds = LedgerQueryRules.amountBounds("超过 20 的")
        #expect(LedgerQueryRules.amountTag(above: bounds.above, below: bounds.below) == ">20")

        let query = LedgerQuery(aggregate: .count, period: .lastCalendarMonth,
                                amountAbove: bounds.above, amountBelow: bounds.below)
        guard case .answer(let answer) = LedgerQueryEngine(manager: m, startDay: 1)
            .run(query, now: now),
              case .count(let counted) = answer.content else {
            Issue.record("查动词应当给出 .count"); return
        }
        let request = LedgerEditRequest(action: .delete, period: .lastCalendarMonth,
                                        amountAbove: bounds.above, amountBelow: bounds.below)
        let plan = try #require(m.bulkEditPlan(request, now: now))
        #expect(counted == plan.matchedCount, "查数出 \(counted) 笔、改命中 \(plan.matchedCount) 笔")
    }

    /// ⚠️ 读不出阈值时**照旧拒绝** —— 放宽的是「带得出数」的那一半，⛔ 不是整条。
    @Test("说不出一个数：范围咽喉照旧把它顶回去")
    func wordyAmountsStillRefuse() {
        #expect(LedgerEditRules.refusal(for: "把超过一万的都删掉") == .amountSelection)
        let vague = LedgerEditRules.resolve(utterance: "把大额的那几笔都删掉", raw: [:])
        #expect(vague.amountTag == nil)
        #expect(LedgerEditRules.unsupported(vague) == .needsNarrowerScope)
    }
}

// MARK: - 动作来源约束（ROOT-A2-01）

@MainActor
struct BulkActionEvidenceTests {
    @Test("模型独自给出的每一种动作都不能生成可写预览")
    func modelAloneCannotAuthorizeAnyAction() throws {
        let m = try makeManager()
        let seeded = try seedLedger(m)
        let before = seeded.map { ($0.id, $0.category, $0.amount, $0.merchant) }
        let phrases = ["Tesco belongs with Groceries", "Tesco 属于日用这一类", "Tesco dans la catégorie Courses",
                       "Tesco gehört zu Lebensmittel", "Tesco en la categoría Compras", "Tesco na categoria Compras"]
        for text in phrases {
            #expect(LedgerEditRules.actionPrior(text) == nil)
            for action in LedgerEditAction.allCases {
                let request = LedgerEditRules.resolve(utterance: text,
                    raw: ["action": action.rawValue, "merchant": "Tesco", "category": "Groceries",
                          "targetCategory": "Groceries", "targetKind": "reimbursable"],
                    categories: ["Groceries", "Dining"], merchants: ["Tesco"])
                #expect(request.hasUnstatedAction)
                #expect(LedgerEditRules.unsupported(request) == .actionNotStated)
                #expect(throws: BulkLedgerRefusal.invalidRequest) {
                    _ = try m.applyBulkEdit(request, now: now)
                }
            }
        }
        for (row, snapshot) in zip(seeded, before) {
            #expect(row.id == snapshot.0)
            #expect(row.category == snapshot.1)
            #expect(row.amount == snapshot.2)
            #expect(row.merchant == snapshot.3)
        }
        #expect(m.rangeTransactions(from: local(2026, 7, 1), to: local(2026, 9, 1)).count == 5)
    }

    @Test("用户实际说出的分类动作不能被模型删除覆盖")
    func lexicalActionWinsOverModelDeletion() {
        let request = LedgerEditRules.resolve(utterance: "Move all Tesco entries to Groceries",
            raw: ["action": "delete", "merchant": "Tesco"], categories: ["Groceries"], merchants: ["Tesco"])
        #expect(request.action == .recategorize)
        #expect(!request.hasUnstatedAction)
        #expect(request.targetCategory == "Groceries")
        #expect(LedgerEditRules.unsupported(request) == nil)
    }

    @Test("独立明确删除仍走原有范围与确认门")
    func explicitDeleteKeepsExistingConfirmationBoundary() throws {
        let m = try makeManager()
        try seedLedger(m)
        let request = LedgerEditRules.resolve(utterance: "Delete all Tesco entries from last month",
            raw: ["action": "recategorize"], merchants: ["Tesco"])
        #expect(request.action == .delete)
        #expect(!request.hasUnstatedAction)
        #expect(LedgerEditRules.unsupported(request) == nil)
        #expect(throws: BulkLedgerRefusal.invalidRequest) {
            _ = try m.applyBulkEdit(request, now: now)
        }
        #expect(m.rangeTransactions(from: local(2026, 7, 1), to: local(2026, 9, 1)).count == 5)
    }

    /// 合并 v28 时补（2026-10-31，主会话：删账句必须保住删的动作）：U-3 · E-b 的「用户自己点的落点」⛔ 不许把一句删账指令变成
    /// 改分类 / 改账户。「on the Gym card」「en Transporte」说的是那一笔**所在**的卡 / 分类；批量动作表没收的删账说法（scrap / quita）
    /// 由 v28 的单笔删账指令认出 ⇒ E-b 让路 ⇒ 照旧没有动作证据、问一句（模型那一格给 recategorize 也⛔ 采用）。
    @Test("目标证据⛔ 盖过删账指令：落点照旧没有动作证据（拒 → 拒）", arguments: [
        ("scrap the £35 coffee on the Gym card", ["Groceries"], ["Gym card"]),
        ("quita el gasto de 35 € en Transporte", ["Transporte"], [String]()),
    ])
    func targetEvidenceNeverOverridesADeleteCommand(_ text: String, _ categories: [String], _ accounts: [String]) {
        #expect(AssistantRouterRules.entryCommand(text)?.kind == .delete)
        #expect(LedgerEditRules.actionPrior(text) == nil)
        #expect(!LedgerEditRules.hasTargetOnlyEvidence(text, categories: categories, accounts: accounts))
        let request = LedgerEditRules.resolve(utterance: text, raw: ["action": "recategorize"],
                                              categories: categories, accounts: accounts)
        #expect(request.hasUnstatedAction)
        #expect(LedgerEditRules.unsupported(request) == .actionNotStated)
    }
}

// MARK: - 批量撤销的来源与完整账本状态（ROOT-AIW-02）

@MainActor
struct BulkRestoreProvenanceTests {
    private func snapshot(_ manager: TransactionManager) -> [EntryRowSnapshot] {
        manager.rangeTransactions(from: .distantPast, to: .distantFuture)
            .map(EntryRowSnapshot.init).sorted { ($0.id?.uuidString ?? "") < ($1.id?.uuidString ?? "") }
    }

    @Test("手动同店税标和共享动作经流水撤销后，来源、文案与完整账本一致", arguments: [LedgerEditAction.setTaxTag, .setSplit])
    func manualMarksRestoreTheirOwnField(_ action: LedgerEditAction) throws {
        let m = try makeManager()
        let rows = try seedLedger(m)
        // 手动已标的首笔不是本次批量目标，应从头到尾保留。
        if action == .setTaxTag { try m.setTaxTag(true, for: rows[0]) }
        else { try m.setSplitTag(true, for: rows[0]) }
        var expected = snapshot(m)
        let request = LedgerEditRequest(action: action, period: .allTime, merchant: "Tesco",
            targetSplit: action == .setSplit ? true : nil, targetTaxTag: action == .setTaxTag ? true : nil)
        let landed = try m.applyBulkEdit(request)
        #expect(landed.payload.matchedCount == 3)
        let original = AssistantActionRecord(key: AssistantActionRecord.bulkEditKey,
                                              changes: [], bulk: landed.payload)
        #expect(original.isUndoable)
        let suite = "A2BulkRestore.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        AssistantActionLog.append(original, defaults)
        let stored = try #require(AssistantActionLog.records(defaults).first?.bulk)
        #expect(stored.action == action.rawValue)

        // 用户又手动撤掉其中一笔的标，并改变分类；撤销不得覆盖这次表态。
        let changed = rows[1]
        if action == .setTaxTag { try m.setTaxTag(false, for: changed) }
        else { try m.setSplitTag(false, for: changed) }
        try m.updateCategory(for: changed, to: "Household", rememberRule: false)
        let changedSnapshot = EntryRowSnapshot(changed)
        let changedIndex = try #require(expected.firstIndex { $0.id == changed.id })
        expected[changedIndex] = changedSnapshot
        let plan = try #require(m.bulkRestorePlan(stored))
        #expect(plan.recordedCount == 3)
        #expect(plan.matchedCount == 2)
        #expect(plan.isPartial)
        let restored = try m.applyBulkRestore(stored)
        #expect(restored.matchedCount == 2)
        #expect(snapshot(m) == expected)

        let receipt = AssistantActionRecord.bulkRestoreRecord(source: stored, restoredCount: restored.matchedCount)
        #expect(receipt.key == AssistantActionRecord.bulkEditUndoKey)
        #expect(receipt.bulk?.action == action.rawValue)
        #expect(!receipt.isUndoable)
        #expect(receipt.bulk?.canUndo == false)
        #expect(receipt.bulk?.restore.isEmpty == true)
        for lang in ["zh-Hans", "en", "fr", "de", "es", "pt"] {
            #expect(receipt.title(lang) == AssistantBulkRestoreText.title(action: action, count: 2, applied: true, lang: lang))
            #expect(receipt.title(lang) != AssistantBulkRestoreText.title(action: .recategorize, count: 2, applied: true, lang: lang))
        }
        AssistantActionLog.append(receipt, defaults)
        #expect(AssistantActionLog.records(defaults).first == receipt)
    }

    @Test("旧批量分类撤销日志仍能解码；新撤销键即使带恢复凭据也不再给撤销")
    func legacyLogsAndNoUndoOfUndo() throws {
        let legacy = Data("""
        {"id":"84B3F940-DA6B-4FF4-8067-15BD269D9EBB","date":0,"key":"bulkLedgerEdit","changes":[],"bulk":{"action":"recategorize","matchedCount":1,"restore":[],"truncated":false}}
        """.utf8)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        let old = try decoder.decode(AssistantActionRecord.self, from: legacy)
        #expect(old.title("en") == "Moved 1 entry back to their old categories")
        #expect(!old.isUndoable)
        let m = try makeManager()
        try seedLedger(m)
        let payload = try m.applyBulkEdit(tescoLastMonth(), now: now).payload
        let forgedUndo = AssistantActionRecord(key: AssistantActionRecord.bulkEditUndoKey, changes: [], bulk: payload)
        #expect(payload.canUndo)
        #expect(!forgedUndo.isUndoable)
        var truncated = payload
        truncated = BulkActionPayload(action: truncated.action, matchedCount: truncated.matchedCount,
                                      target: truncated.target, restore: truncated.restore, truncated: true)
        #expect(!truncated.canUndo)
    }
}


@MainActor
@Suite("一句话分类来源与真实商户规则")
struct SentenceCategoryRuleEvidenceTests {
    @Test("真实规则覆盖模型猜测，明确本笔选择受保护；无规则建议留noEvidence")
    func categoryRuleAndHumanChoiceStayDistinct() throws {
        let manager = try makeManager()
        try manager.upsertRule(merchant: "Tesco", category: "Groceries")
        let categories = ["Dining", "Groceries"]
        let model = LedgerSentenceRules.resolve(utterance: "Tesco £27", raw: ["merchant": "Tesco", "category": "Dining"], categories: categories, homeCurrency: "GBP")
        let ruled = LedgerSentenceExtractor.applyingCategoryRule(to: model, manager: manager)
        #expect(ruled.category == "Groceries")
        #expect(ruled.categoryEvidence == .merchantRule)
        var renamed = ruled
        renamed.merchant = "Other Shop"
        #expect(LedgerSentenceExtractor.applyingCategoryRule(to: renamed, manager: manager).category == nil)
        let explicit = LedgerSentenceRules.resolve(utterance: "Tesco £27 category Dining", raw: ["merchant": "Tesco", "category": "Groceries"], categories: categories, homeCurrency: "GBP")
        #expect(LedgerSentenceExtractor.applyingCategoryRule(to: explicit, manager: manager).category == "Dining")
        let unknown = LedgerSentenceRules.resolve(utterance: "Other Shop £27", raw: ["merchant": "Other Shop", "category": "Dining"], categories: categories, homeCurrency: "GBP")
        let retained = LedgerSentenceExtractor.applyingCategoryRule(to: unknown, manager: manager)
        #expect(retained.category == "Dining")
        #expect(retained.categoryEvidence == .noEvidence)
        let audit = DraftAudit.audit(draft: retained.transactionDraft(today: now), ocrText: "Other Shop £27", knownCategories: categories)
        #expect(audit.suspicion(.category)?.kind == .noEvidence)
        #expect(try manager.context.fetchCount(FetchDescriptor<Transaction>()) == 0)
    }

}
