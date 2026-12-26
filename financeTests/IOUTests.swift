//
//  IOUTests.swift
//  financeTests
//
//  钉住模块「借出借入」（`finance/IOUView.swift`，2026-08-18 轮 R-M2）。
//
//  每一条都对应一次真的会静默出事的形状：
//
//   ① **`signedPrincipal` 就是 `tx.amount`，两档都是**（勘定 ⑧）——
//      谁把它改回 `kind == .loanOut ? +amount : -amount`，回款行的方向会被翻回去，
//      余额恰好差两倍。这里用「借出 500、还 200」钉住余额必须是 300。
//   ② **铁律②：`settledAt` 永不参与余额计算** —— 「标记说结清了、算术说还欠 40」
//      那一格，页面必须显示 40（spec §0.2-2 点名要求的那条会红的测试）。
//   ③ **两格合计永不合成净额**（宪章⑨）——「A 欠我 100、我欠 B 100」不是 0。
//   ④ **双币种一格**（§0.2-3：单币种账本上这条不可见，测试必须自带双币种数据）。
//   ⑤ **归档走「改」动词的 `.settle`**：一次动作一个时刻 / 已结清的不再动 /
//      撤销把旧标记逐笔写回去；卡上的 N 取自 Plan（R-X 起借贷档商户维走词边界，
//      同姓不互圈；词边界前缀仍圈得到桶里的兄弟拼写 —— 两条都有会红的读者）。
//   ⑧ **左滑那两扇门**（2026-09-01 用户拍板）：门 A「钱到手了」记一笔真的还款
//      把这一格余额抵平再归档、门 B「算了」只归档。三档余额矩阵 / 多币种只抵自己那一格 /
//      撤销把行与标记一起撤 —— 判据全在 `finance/Services/IOUSettleLedger.swift`。
//   ⑥ **「不学规则」守卫**：种子「借还款」下 AI 拒学、手写放行（复用人情往来的
//      同一条咽喉，`ModuleRegistry.suppressesRuleLearning`）。
//   ⑦ **扳机白名单**：裸「借」「还」「loan」都不收（「借书」「还有」「Loans2Go」）。
//
//  ⚠️ UserDefaults 一律注入；⚠️ 零 `import FoundationModels`。
//

import Testing
import Foundation
import SwiftData
@testable import finance

// MARK: - 脚手架

private func makeDefaults(_ label: String = #function) -> UserDefaults {
    let suite = "IOUTests.\(label).\(UUID().uuidString)"
    UserDefaults.standard.removePersistentDomain(forName: suite)
    return UserDefaults(suiteName: suite)!
}

private func dropDefaults(_ defaults: UserDefaults) {
    // v7（T）：模块开关是 shim（`ModuleToggle.isOn` 不读 defaults）、语言跟系统 —— 1.0 那几个键都不存在了；
    // 套件名每个用例一份（`makeDefaults`），用完整份删掉。
    for name in defaults.dictionaryRepresentation().keys { defaults.removeObject(forKey: name) }
}

@MainActor
private func makeManager(_ defaults: UserDefaults) throws -> TransactionManager {
    let schema = Schema(versionedSchema: StreetSchemaV1.self)
    let container = try ModelContainer(
        for: schema,
        configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    return TransactionManager(context: ModelContext(container), defaults: defaults)
}

private func day(_ year: Int, _ month: Int, _ dayOfMonth: Int) -> Date {
    Calendar.current.date(from: DateComponents(year: year, month: month, day: dayOfMonth))!
}

/// 1.0：播下「借还款」并把模块打开。v7（T）：没有模块开关（欠条恒开，`ModuleToggle` shim）、也没有模块播种 ⇒ 什么都不做；
/// 留着这个名字只为让下面几个调用点原样读得懂。
@MainActor
private func plantIOU(_ manager: TransactionManager, _ defaults: UserDefaults) throws {
    #expect(ModuleToggle.isOn(.iouLedger, defaults))
}

/// 存一笔借贷行。⚠️ 金额/日期各不相同 —— save 的 60 秒幂等守卫锚在
/// 「同商户同金额同币种同一天」上，测试数据撞上它会被静默吞掉一笔。
@MainActor
@discardableResult
private func saveLoan(_ manager: TransactionManager,
                      _ merchant: String, _ amount: Double,
                      currency: String = "GBP",
                      kind: LedgerEntryKind = .loanOut,
                      date: Date = day(2026, 3, 1),
                      category: String? = nil) throws -> Transaction {
    try manager.save(amount: amount, currency: currency, merchant: merchant,
                     date: date, category: category, entryKind: kind.rawValue).transaction
}

@MainActor
private func allRows(_ manager: TransactionManager) throws -> [Transaction] {
    try manager.context.fetch(FetchDescriptor<Transaction>())
}

// MARK: - ① 方向与余额（全部算术）

@MainActor
struct IOULedgerArithmeticTests {

    /// ⭐ 勘定 ⑧：两档都是 `tx.amount`，⛔ 不按 kind 翻符号。
    @Test("signedPrincipal 就是 amount —— 两档都是")
    func signedPrincipalIsAmountForBothKinds() throws {
        let defaults = makeDefaults()
        defer { dropDefaults(defaults) }
        let manager = try makeManager(defaults)

        let out = try saveLoan(manager, "张三", 500, kind: .loanOut, date: day(2026, 3, 1))
        let back = try saveLoan(manager, "张三", -200, kind: .loanRepay, date: day(2026, 3, 2))
        #expect(IOULedger.signedPrincipal(out) == 500)
        #expect(IOULedger.signedPrincipal(back) == -200,
                "回款行的金额本身已经是负数 —— 再按 kind 翻一次符号，余额会差两倍")

        let buckets = IOULedger.buckets(try allRows(manager))
        #expect(buckets.count == 1)
        #expect(buckets.first?.balance == 300)
    }

    /// 部分还款 / 多次还款 / 还多了翻负 —— 全是同一条算术，零状态机。
    @Test("余额算术：部分还款、多次还款、还多了翻负")
    func balanceArithmeticHandlesEveryDirection() throws {
        let defaults = makeDefaults()
        defer { dropDefaults(defaults) }
        let manager = try makeManager(defaults)

        try saveLoan(manager, "张三", 500, date: day(2026, 3, 1))
        try saveLoan(manager, "张三", -200, kind: .loanRepay, date: day(2026, 3, 5))
        try saveLoan(manager, "张三", -400, kind: .loanRepay, date: day(2026, 3, 9))

        let bucket = try #require(IOULedger.buckets(try allRows(manager)).first)
        #expect(bucket.balance == -100, "还多了 = 反过来欠他，⛔ 不夹到 0")
        #expect(bucket.count == 3)
    }

    /// ⭐⭐ 宪章⑨：「A 欠我 100、我欠 B 100」合成一个 0 是撒谎。
    @Test("两格合计不合成净额")
    func owedTotalsNeverNet() throws {
        let defaults = makeDefaults()
        defer { dropDefaults(defaults) }
        let manager = try makeManager(defaults)

        try saveLoan(manager, "张三", 100, date: day(2026, 3, 1))
        try saveLoan(manager, "李四", -100, kind: .loanRepay, date: day(2026, 3, 2))

        let buckets = IOULedger.buckets(try allRows(manager))
        #expect(IOULedger.owedToMe(buckets) == [.init(currency: "GBP", amount: 100)])
        // ⚠️ 「我欠别人」印的是绝对值 —— 方向由标签说，⛔ 不是「我欠别人 −£100」。
        #expect(IOULedger.owedByMe(buckets) == [.init(currency: "GBP", amount: 100)])
    }

    /// 恰好抵成 0 的桶不进任何一格合计（一行「£0.00」在「别人欠我」下面没有信息）。
    @Test("余额为 0 的桶不进两格合计")
    func zeroBalanceBucketsStayOutOfTotals() throws {
        let defaults = makeDefaults()
        defer { dropDefaults(defaults) }
        let manager = try makeManager(defaults)

        try saveLoan(manager, "王五", 50, date: day(2026, 3, 1))
        try saveLoan(manager, "王五", -50, kind: .loanRepay, date: day(2026, 3, 2))

        let buckets = IOULedger.buckets(try allRows(manager))
        #expect(buckets.first?.balance == 0)
        #expect(IOULedger.owedToMe(buckets).isEmpty)
        #expect(IOULedger.owedByMe(buckets).isEmpty)
    }

    /// §0.2-3：双币种一格 —— 一个人两种币是两行，两格合计按币种堆叠、币种码升序。
    @Test("双币种：一个人两行，合计按币种堆叠")
    func dualCurrencyMakesTwoBuckets() throws {
        let defaults = makeDefaults()
        defer { dropDefaults(defaults) }
        let manager = try makeManager(defaults)

        try saveLoan(manager, "张三", 300, currency: "GBP", date: day(2026, 3, 1))
        try saveLoan(manager, "张三", 80, currency: "EUR", date: day(2026, 3, 2))
        try saveLoan(manager, "李四", -40, currency: "EUR", kind: .loanRepay,
                     date: day(2026, 3, 3))

        let buckets = IOULedger.buckets(try allRows(manager))
        #expect(buckets.count == 3, "币种进桶键：张三两行、李四一行")
        #expect(Set(buckets.filter { $0.display == "张三" }.map(\.currency)) == ["EUR", "GBP"])
        // 币种码升序 —— 两个 StatBlock 的行序必须一致且确定。
        #expect(IOULedger.owedToMe(buckets).map(\.currency) == ["EUR", "GBP"])
        #expect(IOULedger.owedByMe(buckets) == [.init(currency: "EUR", amount: 40)])
    }

    /// 币种码归一（trim + 大写）—— `gbp` 与 `GBP ` 是同一种币。
    /// ⚠️ `save()` 入库时已归一，这里直接喂 `IOULedger.buckets` 验**纯函数自己**那道闸。
    @Test("币种码归一：gbp 与 GBP 同桶")
    func currencyCodesAreNormalized() throws {
        let defaults = makeDefaults()
        defer { dropDefaults(defaults) }
        let manager = try makeManager(defaults)
        let a = try saveLoan(manager, "张三", 100, date: day(2026, 3, 1))
        let b = try saveLoan(manager, "张三", 60, date: day(2026, 3, 2))
        // 绕过 save 的归一，直接把库里那一格改脏（导入的备份就可能长这样）。
        a.currencyCode = "gbp"
        b.currencyCode = "GBP "
        #expect(IOULedger.buckets([a, b]).count == 1)
    }

    /// 商户合并判据走 `merchantBuckets`（词边界前缀），⛔ 不在这一页另写一套。
    @Test("同一个人的不同写法归一个桶；词边界外的不并")
    func spellingsMergeByWordBoundary() throws {
        let defaults = makeDefaults()
        defer { dropDefaults(defaults) }
        let manager = try makeManager(defaults)

        try saveLoan(manager, "Zhang San", 100, date: day(2026, 1, 1))
        try saveLoan(manager, "Zhang San Home", 200, date: day(2026, 1, 2))
        try saveLoan(manager, "Zhang San", 50, date: day(2026, 1, 3))
        try saveLoan(manager, "Zhangsanity", 40, date: day(2026, 1, 4))

        let buckets = IOULedger.buckets(try allRows(manager))
        let merged = try #require(buckets.first { $0.count == 3 })
        #expect(merged.display == "Zhang San", "显示名 = 最常拼写")
        #expect(merged.balance == 350)
        #expect(buckets.contains { $0.display == "Zhangsanity" && $0.count == 1 },
                "词边界之外的名字被并进来了 —— merchantBuckets 的判据被绕过了")
    }

    /// 档位筛选：普通消费、别的档、以及**不认识的档位串**都不进这本账。
    @Test("只吃借贷两档：plain、topUp、不认识的串全部出局")
    func onlyLoanKindsEnterTheLedger() throws {
        let defaults = makeDefaults()
        defer { dropDefaults(defaults) }
        let manager = try makeManager(defaults)

        try saveLoan(manager, "张三", 500, date: day(2026, 3, 1))
        _ = try manager.save(amount: 30, currency: "GBP", merchant: "张三",
                         date: day(2026, 3, 2))                       // 普通消费
        _ = try manager.save(amount: 100, currency: "GBP", merchant: "张三",
                         date: day(2026, 3, 3),
                         entryKind: LedgerEntryKind.topUp.rawValue)   // 充值
        _ = try manager.save(amount: 77, currency: "GBP", merchant: "张三",
                         date: day(2026, 3, 4),
                         entryKind: "futureKind2031")                 // 未来版本的档位

        let rows = try allRows(manager)
        #expect(rows.count == 4)
        let bucket = try #require(IOULedger.buckets(rows).first)
        #expect(bucket.count == 1)
        #expect(bucket.balance == 500,
                "跟张三吃的饭、他的充值、未来档位的行被算进借贷余额了")
        // 判据单点：`isLoanRow` 转调 `LedgerKindBridge`，不认识的串谁都不是。
        #expect(IOULedger.isLoanRow(rows.first { $0.entryKind == "futureKind2031" }!) == false)
    }

    /// 排序：最近一笔在前，同分按名字升序（要一个确定的序）。
    @Test("桶按最近一笔倒序，同分按名字升序")
    func sortIsDeterministic() throws {
        let defaults = makeDefaults()
        defer { dropDefaults(defaults) }
        let manager = try makeManager(defaults)

        try saveLoan(manager, "Alice", 10, date: day(2026, 2, 1))
        try saveLoan(manager, "Bob", 20, date: day(2026, 3, 1))
        try saveLoan(manager, "Carol", 30, date: day(2026, 3, 1))

        let buckets = IOULedger.buckets(try allRows(manager))
        #expect(buckets.map(\.display) == ["Bob", "Carol", "Alice"])
    }

    /// 英文单复数是英文自己的事（同 `EnglishPluralTests` 钉的形状）。
    @Test("entryCountEN 的单复数")
    func englishPluralsAreHandled() {
        #expect(IOULedger.entryCountEN(1) == "1 entry")
        #expect(IOULedger.entryCountEN(3) == "3 entries")
    }
}

// MARK: - ② 铁律②：settledAt 只是归档标记

@MainActor
struct IOUSettleMarkerTests {

    /// 归档判据是「**全部**行都带标记」—— 剩一笔没标就说明这段关系还没归完。
    @Test("有任意一行没带标记就不算归档")
    func partialMarksDoNotArchive() throws {
        let defaults = makeDefaults()
        defer { dropDefaults(defaults) }
        let manager = try makeManager(defaults)

        let a = try saveLoan(manager, "老王", 500, date: day(2026, 3, 1))
        let b = try saveLoan(manager, "老王", -500, kind: .loanRepay, date: day(2026, 3, 2))
        a.settledAt = day(2026, 3, 3)
        // b 没标。
        let bucket = try #require(IOULedger.buckets([a, b]).first)
        #expect(bucket.isSettled == false)
        #expect(bucket.balance == 0, "两清是余额的事，归档是标记的事 —— 两件事互不代替")
    }
}

// MARK: - ③ 结清走「改」动词的 `.settle`

@MainActor
struct IOUSettleActionTests {

    /// 页面递给批量那条路的请求形状：全时段 + 商户 + `kind: .loan`。
    /// ⭐ R-X：merchant 递的是**桶键**不是显示名 —— 显示名可能比桶里别的拼写长，
    /// 词边界判据下传它会漏圈非前缀关系的兄弟拼写（`IOUView.settleRequest` 的碑）。
    @Test("settleRequest：全时段、按人（桶键）、只圈借贷档")
    func settleRequestShape() {
        let bucket = IOULedger.Bucket(bucketKey: "张三", display: "张三·房租", currency: "GBP",
                                      balance: 300, count: 2, lastDate: day(2026, 3, 1),
                                      isSettled: false, items: [])
        let request = IOUView.settleRequest(for: bucket)
        #expect(request.action == .settle)
        #expect(request.period == .allTime, "借出去的钱不按月结算")
        #expect(request.merchant == "张三", "⛔ 不是 display —— 递桶键")
        #expect(request.kind == .loan)
        #expect(request.hasScope, "零筛选维度的 settle 会被范围咽喉拒掉")
    }

    /// 一次动作一个时刻；别人的账不动；已结清的不再动（重跑 = 空操作）。
    @Test("结清：同一时刻、只动这个人、幂等")
    func settleStampsOneMomentAndIsIdempotent() throws {
        let defaults = makeDefaults()
        defer { dropDefaults(defaults) }
        let manager = try makeManager(defaults)

        try saveLoan(manager, "老王", 500, date: day(2026, 3, 1))
        try saveLoan(manager, "老王", -200, kind: .loanRepay, date: day(2026, 3, 5))
        try saveLoan(manager, "李四", 90, date: day(2026, 3, 2))

        let request = LedgerEditRequest(action: .settle, period: .allTime,
                                        merchant: "老王", kind: .loan)
        let plan = try #require(manager.bulkEditPlan(request))
        #expect(plan.matchedCount == 2)

        let result = try manager.applyBulkEdit(request)
        #expect(result.plan.matchedCount == 2)

        let rows = try allRows(manager)
        let stamps = Set(rows.filter { $0.merchant == "老王" }.compactMap(\.settledAt))
        #expect(stamps.count == 1, "整批必须写同一个时刻 —— 逐笔 Date() 会造出一堆假分组")
        #expect(rows.first { $0.merchant == "李四" }?.settledAt == nil)

        // 幂等：已结清的不再动 —— 第二次 Plan 一笔都圈不到。
        let second = try #require(manager.bulkEditPlan(request))
        #expect(second.changesNothing)
    }

    /// 撤销：逐笔把旧的 `settledAt` 写回去（这里 = 全部写回 nil）。
    @Test("撤销结清：旧标记逐笔还原")
    func undoRestoresOldMarks() throws {
        let defaults = makeDefaults()
        defer { dropDefaults(defaults) }
        let manager = try makeManager(defaults)

        try saveLoan(manager, "老王", 500, date: day(2026, 3, 1))
        try saveLoan(manager, "老王", -200, kind: .loanRepay, date: day(2026, 3, 5))

        let request = LedgerEditRequest(action: .settle, period: .allTime,
                                        merchant: "老王", kind: .loan)
        let result = try manager.applyBulkEdit(request)
        #expect(result.payload.canUndo)
        #expect(try allRows(manager).allSatisfy { $0.settledAt != nil })

        let restored = try manager.applyBulkRestore(result.payload)
        #expect(restored.matchedCount == 2)
        #expect(try allRows(manager).allSatisfy { $0.settledAt == nil },
                "撤销之后标记必须回到结清之前的样子（这里 = 没结清）")
    }

    /// ⭐ R-X（2026-08-19，结清 R-M-1）：借贷档的商户维改**词边界**之后，
    /// 「张三」不再圈进「张三丰」—— 分桶与批量两把尺在借贷档上**同构**了。
    /// （这条测试原来钉的是相反的行为「子串过圈如实计入 Plan」——那是当时的
    /// 已知边界不是目标；改判据后 Plan 与桶数一致，改写成钉新边界。）
    @Test("同姓不互圈：「张三」的 Plan 只有张三自己的行（R-M-1 结清）")
    func loanMerchantUsesWordBoundary() throws {
        let defaults = makeDefaults()
        defer { dropDefaults(defaults) }
        let manager = try makeManager(defaults)

        try saveLoan(manager, "张三", 500, date: day(2026, 3, 1))
        try saveLoan(manager, "张三丰", 80, date: day(2026, 3, 2))

        // 分桶把他们分成两个人（词边界）……
        #expect(IOULedger.buckets(try allRows(manager)).count == 2)
        // ……批量的商户维（借贷档）现在用同构的词边界：只圈张三那 1 笔。
        let plan = try #require(manager.bulkEditPlan(
            LedgerEditRequest(action: .settle, period: .allTime,
                              merchant: "张三", kind: .loan)))
        #expect(plan.matchedCount == 1)
        // 张三丰自己的 Plan 也只有他自己。
        let other = try #require(manager.bulkEditPlan(
            LedgerEditRequest(action: .settle, period: .allTime,
                              merchant: "张三丰", kind: .loan)))
        #expect(other.matchedCount == 1)
    }

    /// ⭐ R-X 反向防线：词边界**前缀**仍然要圈得到 —— 「老王」的桶里被
    /// `merchantBuckets` 前缀合并进来的「老王 备注」拼写，结清时一笔都不许漏
    /// （漏圈 = 结清静默漏行，撤销条也撤不回没动过的行）。
    @Test("词边界前缀仍圈得到：「王小明」结清连「王小明 备注」一起")
    func loanWordBoundaryPrefixStillReaches() throws {
        let defaults = makeDefaults()
        defer { dropDefaults(defaults) }
        let manager = try makeManager(defaults)

        // ⚠️ 名字要 ≥3 字符：`merchantBuckets` 的词边界前缀合并要求桶代表 ≥3 字符
        //（防「A」吃掉「A 记牛杂」那族误并），两字名「老王」与「老王 备注」在分桶层
        // 本来就是两个人 —— 那不是本测试要钉的行为。
        try saveLoan(manager, "王小明", 500, date: day(2026, 3, 1))
        try saveLoan(manager, "王小明 备注", -200, kind: .loanRepay, date: day(2026, 3, 5))

        // 分桶把两种拼写并成一个人。
        let buckets = IOULedger.buckets(try allRows(manager))
        #expect(buckets.count == 1)
        let bucket = try #require(buckets.first)
        // 页面递出去的请求（桶键）圈得到两笔 —— Plan 数与桶行数一致。
        let plan = try #require(manager.bulkEditPlan(IOUView.settleRequest(for: bucket)))
        #expect(plan.matchedCount == 2)
    }

    /// ⭐ R-X 成本闸：**普通档的子串召回一寸不退** —— 借贷分岔只作用于借贷行。
    @Test("普通档子串照旧：Tesco 圈得到 TESCO STORES 3421（非借贷行）")
    func plainRowsKeepSubstringRecall() throws {
        let defaults = makeDefaults()
        defer { dropDefaults(defaults) }
        let manager = try makeManager(defaults)

        _ = try manager.save(amount: 12, currency: "GBP", merchant: "TESCO STORES 3421",
                             date: day(2026, 3, 1), category: "日用", allowDuplicate: true)
        _ = try manager.save(amount: 8, currency: "GBP", merchant: "Tesco Express",
                             date: day(2026, 3, 2), category: "日用", allowDuplicate: true)

        let plan = try #require(manager.bulkEditPlan(
            LedgerEditRequest(action: .delete, period: .allTime, merchant: "Tesco")))
        #expect(plan.matchedCount == 2, "普通行的子串召回不许被借贷分岔波及")
    }

    /// ⭐⭐ **`bucketKey` 是 `merchantBuckets` 选出的桶代表**（桶里最短的归一化名），
    /// ⛔ 不是「最近那一笔的归一名」——后者在三种拼写的桶上会漏圈兄弟拼写：
    /// 门 A 抵平了整桶余额、`.settle` 只盖到一部分 ⇒ `isSettled` 恒 false，
    /// 那个人**带着 0 余额留在待办段**（`IOUSettleLedger` 文件头「写入顺序」那一节
    /// 声称已经挡住的正是这一格）。
    ///
    /// ⚠️ 名字要 ≥3 字符：`merchantBuckets` 的前缀合并要求桶代表 ≥3 字符。
    @Test("桶键是桶代表：三种拼写的桶，最新那一笔不是最短拼写也圈得全")
    func bucketKeyIsTheMerchantBucketRepresentative() throws {
        let defaults = makeDefaults()
        defer { dropDefaults(defaults) }
        let manager = try makeManager(defaults)

        // 日期倒序下「王小明 房租」是最新那一笔（⛔ 它不是最短拼写）。
        try saveLoan(manager, "王小明", 50, date: day(2026, 3, 1))
        try saveLoan(manager, "王小明 车费", 200, date: day(2026, 3, 2))
        try saveLoan(manager, "王小明", 50.5, date: day(2026, 3, 3))
        try saveLoan(manager, "王小明 房租", 100, date: day(2026, 3, 4))

        let buckets = IOULedger.buckets(try allRows(manager))
        #expect(buckets.count == 1, "三种拼写没并成一个人 —— merchantBuckets 的判据被绕过了")
        let bucket = try #require(buckets.first)
        #expect(bucket.bucketKey == "王小明", "桶键取成了最新那一笔的拼写，⛔ 不是桶代表")

        let plan = try #require(manager.bulkEditPlan(IOUView.settleRequest(for: bucket)))
        #expect(plan.matchedCount == 4, "needle 漏圈了兄弟拼写 —— 门 A 会只归档一部分")

        _ = try manager.settleIOU(door: .moneyBack,
                                  request: IOUView.settleRequest(for: bucket),
                                  balance: bucket.balance,
                                  currency: bucket.currency,
                                  merchant: bucket.display,
                                  category: IOUSettleLedger.repaymentCategory(bucket.items),
                                  now: day(2026, 3, 10))
        let after = try #require(IOULedger.buckets(try allRows(manager)).first)
        #expect(after.balance == 0)
        #expect(after.isSettled, "这个人带着 0 余额留在待办段 —— 新写的那一行或兄弟拼写没被盖上")
    }

    /// ⭐ 同一个人的两个币种桶，`bucketKey` 必须**同值**（都来自同一次 `merchantBuckets`）——
    /// 修前两边各自从「最近那一笔」重算，跨币种那句提示会静默漏掉。
    @Test("桶键同源：同一个人的两个币种桶，桶键相等")
    func bucketKeysAgreeAcrossCurrencies() throws {
        let defaults = makeDefaults()
        defer { dropDefaults(defaults) }
        let manager = try makeManager(defaults)

        try saveLoan(manager, "王大锤", 300, currency: "GBP", date: day(2026, 3, 1))
        try saveLoan(manager, "王大锤 公司", 40, currency: "GBP", date: day(2026, 3, 2))
        try saveLoan(manager, "王大锤 公司", 80, currency: "EUR", date: day(2026, 3, 3))

        let buckets = IOULedger.buckets(try allRows(manager))
        let gbp = try #require(buckets.first { $0.currency == "GBP" })
        let eur = try #require(buckets.first { $0.currency == "EUR" })
        #expect(gbp.bucketKey == eur.bucketKey,
                "两个币种桶各自从最近那一笔重算桶键 —— 跨作用域那句提示会漏掉")
        #expect(gbp.bucketKey == "王大锤")
    }

    /// ⭐⭐ **两字人名那一格**：`merchantBuckets` 有一道 `count >= 3` 的桶代表守卫、
    /// `LedgerRowMatcher` 借贷支**没有** ⇒ 「张三」与「张三 老家」在这一页是**两行**、
    /// 在 needle 下是**一个人**。门 A 只抵「张三」那一格的钱，归档却把另一桶整段收走 ——
    /// 这一条钉住那件事**在卡上说得出来**（判据 = Plan 的笔数 > 这一桶未归档的笔数）。
    @Test("两字人名：分桶两个人、needle 一个人 —— 卡上那句披露必须出现")
    func shortNamesSplitInBucketsButShareOneNeedle() throws {
        let defaults = makeDefaults()
        defer { dropDefaults(defaults) }
        let manager = try makeManager(defaults)

        try saveLoan(manager, "张三", 100, date: day(2026, 3, 1))
        try saveLoan(manager, "张三 老家", 500, date: day(2026, 3, 2))

        let buckets = IOULedger.buckets(try allRows(manager))
        #expect(buckets.count == 2, "两字名的 `count >= 3` 守卫没生效 —— 这一条的前提变了")

        let short = try #require(buckets.first { $0.bucketKey == "张三" })
        let plan = try #require(manager.bulkEditPlan(IOUView.settleRequest(for: short)))
        let outstanding = short.items.filter { $0.settledAt == nil }.count
        #expect(outstanding == 1)
        #expect(plan.matchedCount == 2, "needle「张三」圈不到「张三 老家」—— 这一条的前提变了")
        #expect(plan.matchedCount > outstanding,
                "判据算不出「归档伸出了这一格」⇒ 卡上那句披露不会出现，另一桶被静默收走")
    }
}

// MARK: - ⑧ 两扇门（2026-09-01 用户拍板）

/// 口径那一半（纯函数，零 fetch）。
struct IOUSettleDoorRulesTests {

    /// ⭐ 还款金额恒为 `-balance`：**两个方向同一条算术，零分支**。
    @Test("还款金额：正余额记负数、负余额记正数、零余额一行都不写")
    func repaymentAmountCoversBothDirections() {
        #expect(IOUSettleLedger.repayment(balance: 300, currency: "GBP") == -300)
        #expect(IOUSettleLedger.repayment(balance: -200, currency: "GBP") == 200,
                "我欠他 200 时门 A 记的是「我还给他 200」—— 砍掉这一档等于让借入的人只能走门 B")
        #expect(IOUSettleLedger.repayment(balance: 0, currency: "GBP") == nil)
    }

    /// 判零在**最小单位整数**上做：浮点尾巴⛔ 不许变成一行 0.01 的还款。
    @Test("还款金额：小于最小单位的余额判成 0")
    func repaymentIgnoresSubMinorUnitResidue() {
        #expect(IOUSettleLedger.repayment(balance: 0.004, currency: "GBP") == nil)
        #expect(IOUSettleLedger.repayment(balance: 0.006, currency: "GBP") == -0.01)
        // 零小数位的币种：0.4 日元不是一笔账。
        #expect(IOUSettleLedger.repayment(balance: 0.4, currency: "JPY") == nil)
        #expect(IOUSettleLedger.repayment(balance: 1, currency: "JPY") == -1)
    }

    /// 三档余额 → 几扇门。⛔ 零余额那一档不许摆两颗一模一样的按钮。
    @Test("几扇门：非零两扇、零余额只有一扇")
    func doorCountFollowsTheBalance() {
        #expect(IOUSettleLedger.doors(balance: 40, currency: "GBP") == [.moneyBack, .letGo])
        #expect(IOUSettleLedger.doors(balance: -40, currency: "GBP") == [.moneyBack, .letGo])
        #expect(IOUSettleLedger.doors(balance: 0, currency: "GBP") == [.moneyBack],
                "两清时两扇门做的事逐字节相同 —— 摆两颗按钮只会让人以为漏看了区别")
    }

    /// 门上那三个名字：⛔ 负余额时不许印「钱到手了」（说反了）。
    @Test("门名：三档余额三句，两语都分得开")
    func doorTitlesFollowTheSign() {
        let owed = IOUSettleLedger.doorTitle(.moneyBack, balance: 40, currency: "GBP", lang: "zh-Hans")
        let owing = IOUSettleLedger.doorTitle(.moneyBack, balance: -40, currency: "GBP", lang: "zh-Hans")
        let flat = IOUSettleLedger.doorTitle(.moneyBack, balance: 0, currency: "GBP", lang: "zh-Hans")
        #expect(owed == "钱到手了")
        #expect(owing == "钱还清了")
        #expect(flat == "两清了")
        #expect(IOUSettleLedger.doorTitle(.letGo, balance: 40, currency: "GBP", lang: "zh-Hans") == "算了")
        // 英文侧同样三句各不相同（四语靠中文 key 查表，中文分得开就够）。
        let en = IOUSettleDoor.allCases.map {
            IOUSettleLedger.doorTitle($0, balance: 40, currency: "GBP", lang: "en")
        }
        #expect(Set(en).count == 2)
    }

    /// 空桶（结构上到不了，但 `guard` 比 `!` 诚实）→ nil，让 `save()` 自己兜底。
    /// ⚠️ 「沿用最近那一笔」那一半由 `moneyBackDoorWritesARealRepayment` 在真库上钉。
    @Test("还款行的分类：空桶返回 nil")
    func repaymentCategoryOfAnEmptyBucketIsNil() {
        #expect(IOUSettleLedger.repaymentCategory([]) == nil)
    }
}

@MainActor
struct IOUSettleDoorWriteTests {

    /// 拿到某个人某种币的那一格。
    private func bucket(_ manager: TransactionManager,
                        _ display: String, _ currency: String = "GBP") throws -> IOULedger.Bucket {
        let all = IOULedger.buckets(try allRows(manager))
        return try #require(all.first { $0.display == display && $0.currency == currency })
    }

    @discardableResult
    private func pressDoor(_ manager: TransactionManager,
                           _ door: IOUSettleDoor,
                           _ target: IOULedger.Bucket,
                           now: Date) throws -> TransactionManager.IOUSettleReceipt {
        try manager.settleIOU(door: door,
                              request: IOUView.settleRequest(for: target),
                              balance: target.balance,
                              currency: target.currency,
                              merchant: target.display,
                              category: IOUSettleLedger.repaymentCategory(target.items),
                              now: now)
    }

    /// ⭐⭐ 门 A 的全部形状：金额 / 方向 / 币种 / 档位 / **进合计** / 余额归零 / 全员归档。
    /// ⚠️ 「不计支出」那一格 2026-09-09 随用户改判翻成了「进合计」（往来两档从那天起计入）。
    @Test("门 A：记一笔真的还款把余额抵平，并跟这一批一起归档")
    func moneyBackDoorWritesARealRepayment() throws {
        let defaults = makeDefaults()
        defer { dropDefaults(defaults) }
        let manager = try makeManager(defaults)

        try saveLoan(manager, "老王", 500, date: day(2026, 3, 1), category: "借还款")
        try saveLoan(manager, "老王", -200, kind: .loanRepay, date: day(2026, 3, 5), category: "借还款")
        let stamp = day(2026, 3, 10)

        let receipt = try pressDoor(manager, .moneyBack, try bucket(manager, "老王"), now: stamp)

        let row = try #require(receipt.repayment)
        #expect(row.amount == -300, "他欠我 300，抵平那一行必须是 −300（负数 = 钱回来了）")
        #expect(row.currencyCode == "GBP")
        #expect(row.merchant == "老王")
        #expect(row.date == stamp, "还款记在**今天**，⛔ 不是原来那笔借出的日期")
        #expect(row.category == "借还款", "分类沿用桶里最近那一笔")
        #expect(IOULedger.isLoanRow(row), "那一行必须落在借贷档里，否则它不进这本账的余额")
        // v7（总纲 §7b / DATA-NOTES ⑥-1）：往来族不算花掉，1.0 2026-09-09 那批改判（回款进合计）在 v7 作废 ⇒ 这一句又翻回 `== false`。
        // ⭐ 断言的意图没变：门 A 写下的那一行**必须跟着全 App 唯一那条判据走**（`LedgerEntryKind.countsTowardSpending`），
        //    ⛔ 不许由这条路自己另判一次。
        #expect(!row.countsTowardSpending,
                "门 A 那一行没跟上判据：v7 里往来族（借还 / 回款）不进花掉的合计")

        // 余额由**算术**归零，⛔ 不是被写成 0。
        let after = IOULedger.buckets(try allRows(manager))
        let settled = try #require(after.first { $0.display == "老王" })
        #expect(settled.balance == 0)
        #expect(settled.count == 3, "账本里多了一行，⛔ 不是改了一行")
        #expect(settled.isSettled, "新写的那一行也必须被盖上标记，否则这个人带着 0 余额留在待办段")
        #expect(try allRows(manager).allSatisfy { $0.settledAt == stamp },
                "一次动作一个时刻 —— 新行与旧行必须同一个 stamp")
        // ⭐ AW4 ㉓（AW5-F01 · 裁定 D-6 = 方案 B）改判：原文 `== 3`（「新行已经在里面」）。
        //   新写的那一行生来就带结清标记、不进这一批 ⇒ 这一批只盖那 2 笔已经在账本里的行 ——
        //   与卡上那个 N（`IOUView.requestDoor` 在它写下之前数的）同一批行。
        #expect(receipt.plan.matchedCount == 2, "这一批把门 A 新写的那一行也算进去了 —— 卡上的 N 与落库的数又对不上了")
        #expect(receipt.payload.restore.count == 2, "还原凭据里不该有门 A 新写的那一行（撤销是删掉它）")
    }

    /// 负余额（我欠他）：门 A 记的是「我还给他」—— 正数、钱出去了。
    @Test("门 A：负余额记一笔正数的还款")
    func moneyBackDoorHandlesNegativeBalance() throws {
        let defaults = makeDefaults()
        defer { dropDefaults(defaults) }
        let manager = try makeManager(defaults)

        try saveLoan(manager, "李四", -200, kind: .loanRepay, date: day(2026, 3, 1))
        let receipt = try pressDoor(manager, .moneyBack, try bucket(manager, "李四"),
                                    now: day(2026, 3, 10))
        #expect(try #require(receipt.repayment).amount == 200)
        #expect(try #require(IOULedger.buckets(try allRows(manager)).first).balance == 0)
    }

    /// 余额本来就是 0：门 A 退化成「只归档」——⛔ 一行都不写（0 元的账会被 save 拒掉）。
    @Test("门 A：余额为 0 时一行都不写，只归档")
    func moneyBackDoorAtZeroBalanceWritesNothing() throws {
        let defaults = makeDefaults()
        defer { dropDefaults(defaults) }
        let manager = try makeManager(defaults)

        try saveLoan(manager, "王五", 50, date: day(2026, 3, 1))
        try saveLoan(manager, "王五", -50, kind: .loanRepay, date: day(2026, 3, 2))

        let receipt = try pressDoor(manager, .moneyBack, try bucket(manager, "王五"),
                                    now: day(2026, 3, 10))
        #expect(receipt.repayment == nil)
        #expect(try allRows(manager).count == 2, "凭空多了一行 0 元的账")
        #expect(try allRows(manager).allSatisfy { $0.settledAt != nil })
    }

    /// ⭐ 门 B 原样：**只**打归档标记，账本形状一个字节不变、余额照算术印。
    @Test("门 B：一行都不写，余额原样")
    func letGoDoorOnlyArchives() throws {
        let defaults = makeDefaults()
        defer { dropDefaults(defaults) }
        let manager = try makeManager(defaults)

        try saveLoan(manager, "老王", 500, date: day(2026, 3, 1))
        try saveLoan(manager, "老王", -460, kind: .loanRepay, date: day(2026, 3, 5))

        let receipt = try pressDoor(manager, .letGo, try bucket(manager, "老王"),
                                    now: day(2026, 3, 10))
        #expect(receipt.repayment == nil)
        #expect(try allRows(manager).count == 2, "门 B 往账本里加了一行 —— 铁律②守的就是这一扇")
        let after = try #require(IOULedger.buckets(try allRows(manager)).first)
        #expect(after.isSettled)
        #expect(after.balance == 40, "标了已结清、算术说还欠 40 —— 印的必须是 40")
    }

    /// ⭐⭐ 多币种矩阵：门 A **只抵它自己那一格**（⛔ 绝不跨币种），
    /// 而归档按**人**（`.settle` 没有币种维）—— 两个作用域不一样，这条钉住它。
    @Test("多币种：门 A 只抵这一格的余额，归档跨币种")
    func moneyBackDoorNeverCrossesCurrencies() throws {
        let defaults = makeDefaults()
        defer { dropDefaults(defaults) }
        let manager = try makeManager(defaults)

        try saveLoan(manager, "老王", 300, currency: "GBP", date: day(2026, 3, 1))
        try saveLoan(manager, "老王", 80, currency: "EUR", date: day(2026, 3, 2))

        let receipt = try pressDoor(manager, .moneyBack, try bucket(manager, "老王", "GBP"),
                                    now: day(2026, 3, 10))
        #expect(try #require(receipt.repayment).currencyCode == "GBP")

        let after = IOULedger.buckets(try allRows(manager))
        let gbp = try #require(after.first { $0.currency == "GBP" })
        let eur = try #require(after.first { $0.currency == "EUR" })
        #expect(gbp.balance == 0)
        #expect(eur.balance == 80, "另一种币的余额被动过 —— 门 A 跨币种了")
        #expect(eur.items.count == 1, "另一种币里多了一行 —— 门 A 跨币种写账了")
        #expect(eur.isSettled, "归档走 `.settle`（无币种维）⇒ 按人归档，卡上那句提示钉的就是它")
    }

    /// ⭐ 撤销的原子性：**那一行与标记一起撤**，撤完账本回到按下之前的样子。
    @Test("撤销门 A：还款行删掉、标记逐笔写回")
    func undoMoneyBackRemovesTheRowAndTheMarks() throws {
        let defaults = makeDefaults()
        defer { dropDefaults(defaults) }
        let manager = try makeManager(defaults)

        try saveLoan(manager, "老王", 500, date: day(2026, 3, 1))
        try saveLoan(manager, "老王", -200, kind: .loanRepay, date: day(2026, 3, 5))

        let receipt = try pressDoor(manager, .moneyBack, try bucket(manager, "老王"),
                                    now: day(2026, 3, 10))
        #expect(try allRows(manager).count == 3)

        try manager.undoIOUSettle(receipt)
        let rows = try allRows(manager)
        #expect(rows.count == 2, "撤销留下了那一笔还款 —— 用户以为撤了，账本却说两清")
        #expect(rows.allSatisfy { $0.settledAt == nil }, "标记没写回去")
        #expect(try #require(IOULedger.buckets(rows).first).balance == 300)
    }

    /// 撤销门 B：只把标记写回（没有行要删）。
    @Test("还款行删除并保存后，撤销仍撤回结清标记，债回到待办")
    func undoAfterRepaymentDeletionRestoresMarks() throws {
        let defaults = makeDefaults()
        defer { dropDefaults(defaults) }
        let manager = try makeManager(defaults)
        try saveLoan(manager, "老王", 500, date: day(2026, 3, 1))
        let receipt = try pressDoor(manager, .moneyBack, try bucket(manager, "老王"), now: day(2026, 3, 10))
        let repayment = try #require(receipt.repayment)
        try manager.delete(repayment)
        #expect(!repayment.isDeleted)
        #expect(repayment.modelContext == nil)
        #expect(try allRows(manager).count == 1)
        try manager.undoIOUSettle(receipt)
        let rows = try allRows(manager)
        #expect(rows.count == 1)
        #expect(rows.allSatisfy { $0.settledAt == nil })
        let remaining = try #require(IOULedger.buckets(rows).first)
        #expect(remaining.balance == 500)
        #expect(!remaining.isSettled)
    }

    /// U80 的**跨 context** 那一半（`IOUView.undoCredentialIsValid` 那句「其他 context 保留自己的引用」
    /// 的机器读者）：还款行是在**另一个** `ModelContext` 里删掉并保存的。
    ///
    /// ⚠️ 撤销那一侧手上攥的是**自己 context 里**的那个对象：它既不报 `isDeleted`、`modelContext`
    ///   也不是 nil（同 context 那条才是 nil）—— 所以撤销照常走「验凭据 → 写回标记 → 删行」三步，
    ///   删的是一行库里已经没有的东西。钉的是：这一趟不抛错，标记逐笔写回，债回到待办。
    /// ⚠️ 生产里另开 context 的只有三处（截图 intent 读账并新增一笔、widget 快照只读、备份只读），
    ///   没有一处删行 —— 这一格是**缺读者**、不是缺陷，改前改后都应是绿的；它的「会红」由负对照证明
    ///   （去掉 `undoIOUSettle` 里写回标记那一句，这一条与同 context 那一条一起红 —— 2026-10-13 隔离副本实跑，
    ///   与分析页七组同跑的 23 条里 iOS 27.0 / 26.1 各红这 2 条、别的 21 条照绿；还原后两台各 23/23）。
    @Test("还款行在另一个 context 里删除并保存后，撤销仍撤回结清标记，债回到待办")
    func undoAfterRepaymentDeletionInAnotherContextRestoresMarks() throws {
        let defaults = makeDefaults()
        defer { dropDefaults(defaults) }
        let manager = try makeManager(defaults)
        try saveLoan(manager, "老王", 500, date: day(2026, 3, 1))
        let receipt = try pressDoor(manager, .moneyBack, try bucket(manager, "老王"), now: day(2026, 3, 10))
        let repayment = try #require(receipt.repayment)
        let repaymentID = repayment.id

        // 另一个 context（同一个 container）：按 id 取出那一行，在那边删掉并保存。
        let other = TransactionManager(context: ModelContext(manager.context.container), defaults: defaults)
        let elsewhere = try #require(try other.context.fetch(
            FetchDescriptor<Transaction>(predicate: #Predicate { $0.id == repaymentID })).first)
        try other.delete(elsewhere)

        // 这一侧手上的那个对象：没被标成已删、仍挂在自己的 context 上（同 context 那条才是 nil）。
        #expect(!repayment.isDeleted)
        #expect(repayment.modelContext != nil)
        #expect(try allRows(manager).count == 1, "删行在本 context 的 fetch 里没生效")

        try manager.undoIOUSettle(receipt)

        // 用一个全新的 context 读回库里的真相。
        let fresh = ModelContext(manager.context.container)
        let rows = try fresh.fetch(FetchDescriptor<Transaction>())
        #expect(rows.count == 1, "撤销把已删的还款行带回来了，或者把借出那一行也删了")
        #expect(rows.allSatisfy { $0.settledAt == nil }, "结清标记没写回去")
        let remaining = try #require(IOULedger.buckets(rows).first)
        #expect(remaining.balance == 500)
        #expect(!remaining.isSettled)
    }

    @Test("撤销门 B：标记写回，账行数不变")
    func undoLetGoRestoresMarksOnly() throws {
        let defaults = makeDefaults()
        defer { dropDefaults(defaults) }
        let manager = try makeManager(defaults)

        try saveLoan(manager, "老王", 500, date: day(2026, 3, 1))
        let receipt = try pressDoor(manager, .letGo, try bucket(manager, "老王"),
                                    now: day(2026, 3, 10))
        try manager.undoIOUSettle(receipt)
        #expect(try allRows(manager).count == 1)
        #expect(try allRows(manager).allSatisfy { $0.settledAt == nil })
    }

    /// ⭐ 凭据无效（用户在这中间自己改了那一行的金额）⇒ **整个撤销拒绝、一格都不动**
    /// （逐字照 `unsettleClaim` 那条「⛔ 不许删一半」）。
    /// ⚠️ 抛的是**本模块自己的** `Refusal`，⛔ 不是 `LedgerIntentError.emptyInput`
    /// （那一档上屏是 OCR 那句「没有检测到文本」—— 这一页上没有任何截图）。
    @Test("撤销门 A：那一行被改过就整条拒绝")
    func undoRefusesWhenTheRepaymentWasEdited() throws {
        let defaults = makeDefaults()
        defer { dropDefaults(defaults) }
        let manager = try makeManager(defaults)

        try saveLoan(manager, "老王", 500, date: day(2026, 3, 1))
        let receipt = try pressDoor(manager, .moneyBack, try bucket(manager, "老王"),
                                    now: day(2026, 3, 10))
        // 用户后来自己把那一行改成了别的金额 —— 那是他的明确表态。
        let row = try #require(receipt.repayment)
        row.amount = -123

        #expect(throws: IOUSettleLedger.Refusal.repaymentTouched) {
            try manager.undoIOUSettle(receipt)
        }
        #expect(try allRows(manager).count == 2, "拒绝那一支还是删了一行")
        #expect(try allRows(manager).allSatisfy { $0.settledAt != nil },
                "拒绝那一支把标记撤了一半 —— ⛔ 不许删一半")
    }

    /// ⭐⭐ 凭据的**另外三条腿**：商户 / 日期 / 币种。
    /// `updateTransaction` 恰好会写这三格、且**明确不碰 `settledAt`** ——
    /// 少了这三条判据，用户「把这一行改嫁给另一个人」之后金额与时刻仍然对得上，
    /// 撤销会把他刚改到李四名下的那笔钱**静默删掉**。
    @Test("撤销门 A：商户 / 日期 / 币种被改过同样整条拒绝")
    func undoRefusesWhenTheRepaymentWasMovedOrRedated() throws {
        for leg in ["merchant", "date", "currency"] {
            let defaults = makeDefaults()
            defer { dropDefaults(defaults) }
            let manager = try makeManager(defaults)

            try saveLoan(manager, "老王", 500, date: day(2026, 3, 1))
            let receipt = try pressDoor(manager, .moneyBack, try bucket(manager, "老王"),
                                        now: day(2026, 3, 10))
            let row = try #require(receipt.repayment)
            switch leg {
            case "merchant": row.merchant = "李四"          // 改嫁给另一个人
            case "date":     row.date = day(2026, 4, 1)     // 挪到别的月份
            default:         row.currencyCode = "EUR"       // 改了币种
            }

            #expect(throws: IOUSettleLedger.Refusal.repaymentTouched) {
                try manager.undoIOUSettle(receipt)
            }
            #expect(try allRows(manager).count == 2, "拒绝那一支还是删了一行")
        }
    }

    /// 拒绝那句话**不许**还是 OCR 管线那句 —— 这一格正是本轮回归的判据本身。
    @Test("拒绝话术：点名的是「那笔还款被动过」，⛔ 不是「没有检测到文本」")
    func refusalTextNamesTheRepaymentNotOCR() {
        let mine = IOUSettleLedger.Refusal.text(.repaymentTouched, lang: "zh-Hans")
        #expect(mine != LedgerIntentError.emptyInput.localizedMessage,
                "撤销拒绝复用了 OCR 那句「没有检测到文本」—— 这一页上没有任何截图")
        #expect(mine.contains("还款"))
        #expect(IOUSettleLedger.Refusal.text(.repaymentTouched, lang: "en")
                != IOUSettleLedger.Refusal.text(.repaymentTouched, lang: "zh-Hans"))
    }

    /// ⭐⭐ 门 A 那一行的分类**⛔ 不许被一条人名规则改写**。
    ///
    /// ⚠️ 规则必须建在借贷行**之后**：建在之前那一行自己就先被归成「餐饮」了，
    /// 这条测试会变成一道永远绿的门 —— 顺序是它的全部价值。
    @Test("门 A：桶里最近一笔是「未分类」时，人名规则⛔ 不许改写那一行的分类")
    func moneyBackRowNeverConsultsMerchantRules() throws {
        let defaults = makeDefaults()
        defer { dropDefaults(defaults) }
        let manager = try makeManager(defaults)

        // 分类留空 ⇒ 落库是哨兵 `Uncategorized`（借出借入页那颗 ＋ 不预选分类）。
        try saveLoan(manager, "老王", 500, date: day(2026, 3, 1))
        #expect(try allRows(manager).allSatisfy { $0.category == "Uncategorized" })
        // 用户后来在分类规则页手写了一条「老王 → 餐饮」（那一格装的是**人名**）。
        try manager.upsertRule(merchant: "老王", category: "餐饮")

        let receipt = try pressDoor(manager, .moneyBack, try bucket(manager, "老王"),
                                    now: day(2026, 3, 10))
        #expect(try #require(receipt.repayment).category == "Uncategorized",
                "门 A 那一行被一条人名规则静默归进了餐饮 —— `consultsMerchantRules` 那道闸没生效")
    }

    /// ⭐ AI 那条路（`.settle`）**恒等于门 B**：它一行账都不新增。
    /// ⚠️ 这一条钉的是「AI 走的语义在界面上仍然存在」那条裁定
    /// （整段在 `LedgerEditAction.settle` 的注释上）。
    @Test("AI 动词 `.settle` 只写记号，⛔ 不新增账行（= 门 B）")
    func assistantSettleVerbIsAlwaysTheLetGoDoor() throws {
        let defaults = makeDefaults()
        defer { dropDefaults(defaults) }
        let manager = try makeManager(defaults)

        try saveLoan(manager, "老王", 500, date: day(2026, 3, 1))
        try saveLoan(manager, "老王", -200, kind: .loanRepay, date: day(2026, 3, 5))

        // 词表：这句话仍然落在 `.settle` 上（⛔ 别为了两扇门去删那些词）。
        #expect(LedgerEditRules.actionPrior("跟老王的账结清了") == .settle)
        #expect(LedgerEditRules.actionPrior("老王把钱还清了") == .settle)

        let request = LedgerEditRequest(action: .settle, period: .allTime,
                                        merchant: "老王", kind: .loan)
        _ = try manager.applyBulkEdit(request, now: day(2026, 3, 10))
        let rows = try allRows(manager)
        #expect(rows.count == 2, "`.settle` 新增了账行 —— 那条路结构上表达不了门 A")
        #expect(try #require(IOULedger.buckets(rows).first).balance == 300,
                "`.settle` 动了余额 —— 它只许写 settledAt")
    }
}

// MARK: - ④ 余额的文字标签（⛔ 不是 SignedAmountText）

struct IOUBalanceLabelTests {

}

// MARK: - ⑤ 注册表那一行 + 种子 + 「不学规则」守卫

@MainActor
struct IOURegistryTests {

    /// ⭐ 面②：用户明确路（规则页手写）仍然通 —— 守卫拦的是猜测，不是意图。
    @Test("手写规则照样写得进去")
    func explicitRuleStillWrites() throws {
        let defaults = makeDefaults()
        defer { dropDefaults(defaults) }
        let manager = try makeManager(defaults)
        try plantIOU(manager, defaults)

        try manager.upsertRule(merchant: "张三", category: "借还款")
        #expect(manager.allRules().map(\.merchantKeyword) == ["张三"])
    }

}

// MARK: - ⑦ 目录卡（教动词）

struct IOUCatalogTests {

}
