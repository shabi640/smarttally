//
//  ExpenseClaimTests.swift
//  financeTests
//
//  钉住模块「报销账」（`finance/Services/ExpenseClaimLedger.swift` +
//  `finance/ExpenseClaimView.swift`，2026-08-18 轮 R-M1）。
//
//  ## 这一族测试真正在守什么
//
//  报销这条路上，**每一种失败都是静默的**：屏幕上那一笔照旧消失、照旧显示「已确认」，
//  只有月末合计里那个数字悄悄错了。于是断言全部下在**钱**上，而不是「函数返回了什么」。
//
//  ## ⚠️⚠️ 2026-09-12 用户改判（答「B 同口径」）：这一族里**哪个数从几变几**
//
//  `reimbursable` 从「不计入」翻成**计入**当月支出，同批「已回款」从 B 案
//  （垫付 0 贡献 + 少回来的补一行普通支出）换成 **C 案**（记一行 `reimbursable` 负数
//  把它抵回去）。整段裁定在 `LedgerEntryKind` / `ExpenseClaimLedger` 两个文件头。
//  ⇒ 本文件里跟着变的数与断言：
//  · ⑤「垫付行不进合计」→ **进**：标成垫付之后合计仍是 **130**（原来是 30）；
//  · ⑤「全额回款：合计不变」→ 合计从 **130 回到 30**（回款行 −100 把它抵掉，
//    原来这一条期望的是「30 → 30，一个像素不变」）；
//  · ⑤「差额回款」仍是 **42**，但**理由换了**：原来是 30 + 补记的 12，
//    今天是 130 − 回款 88；
//  · ⑤「不报了」→ **130 不变**（原来是 30 → 130）；「开关两侧」两侧都是 **130**（原来 30）；
//  · ③「全额回款不新增任何行」→ **记一行回款**（**八格**逐格钉）；
//    「差额补记一行普通支出」→ 「实收 88 ⇒ 回款行 −88，⛔ 没有第二行」；
//    「实收 0 ⇒ 差额行真的长出来」→ 「实收 0 ⇒ `.markOnly`，**零新行**」；
//  · ④ 撤销删的是**回款行**（判据从三格换成六格，见 `repaymentIsPristine`）；
//  · ⑦ 拒绝话术 **5 条 → 4 条**（`notApplicableToRefund` 并进了 `.markOnly`）。
//
//  ## ⚠️ 2026-09-12 **终验**又改的四处（同日、晚于上面那一批）
//
//  · `settled(_:)` 的判据从 `!isRepayment` 换成 **`amount > 0`**，而报销页归档段与
//    钱包那一行的**门**改读 `archive(_:)` —— 一本「只有一行负数垫付行、已归档」的账
//    原来会从两段里同时掉出去（⑧b 那一组的 `archivedNegativeClaimRowStaysReachable`
//    是它的会红读者）；
//  · `settlement` 多一道 `claimedMinor > 0`（垫付额不足一个最小单位 ⇒ `.markOnly`）
//    —— ⚠️ 它收在 `received == nil` **那一支里面**，⛔ 不在函数开头：放在开头会让
//    同一行上的「超额回款拒」与「负实收拒」两条硬边界结构上再也触发不了；
//  · `unsettleClaim` 的期望商户 / 币种取**回执**（写下去那一刻的快照），
//    ⛔ 不再从垫付行现取 ⇒ 调用点多两个实参，④ 那一组的三条腿逐条钉；
//  · `repaymentIsPristine` 的日期那一格**删掉 1 秒容差**、改精确比
//    （亚秒被截掉的凭据在上一格就被挡住了，那条容差一天也没生效过）。
//
//  八组，各自对应一次会静默出事的形状：
//
//  ① **`settlement` 纯函数** —— C 案的全部算术。⭐ 比较在**最小单位整数**上做：
//     `100.0 - 99.9999` 这种浮点尾巴会让「全额」被判成少回来了，于是账本里那一行回款
//     少一分（那一分会进合计、进导出、进分析，而且用户永远不知道它是怎么来的）。
//  ② **分桶** —— 永不跨币种求和（宪章⑨）。⚠️ **单币种账本上这一条不可见**
//     （一桶就是一行），所以这一组每个断言都喂**双币种**。
//  ③ **状态机四态 + 写入路径** —— plain → 垫付 → 已回款 → 撤销回垫付。
//     回款那一行的**八格**逐格钉（金额/币种/日期/商户/分类/备注/档位/结清时刻），
//     因为 C 案的全部代价就是那一行，而那一行是用户三个月后唯一能读到的东西。
//     ⚠️ 「六格」这个词在本文件另有所指（`repaymentIsPristine` 的**凭据**六格：
//     档位/结清时刻/商户/日期/币种/金额）—— ⛔ 两个数别混着读。
//  ④ **撤销凭据** —— 判据是「写进去的值还原封不动」。⚠️ 撤销要**多删一行账**
//     （回款那一行），所以「凭据失效时什么都不做」比别处更贵：删错了没有第二次机会。
//  ⑤ **合计口径** —— 垫付行进合计 / 回款行把它抵回去 / 「不报了」一分不动 /
//     **开关两侧合计逐字相同**（口径铁律①：⛔ 关掉模块不许改数据口径）。
//  ⑥ **情境扳机** —— 门槛 ≥2、白名单穷举、**「垫付」不许命中报销**（它归 AA）。
//  ⑦ **文案** —— 收工四态各写整句、拒绝话术点名、`entryCountEN` 单复数。
//  ⑧ **钱包往来区那一行（原概览卡）的三态**（2026-08-31 B 档）—— 待回优先 /
//     待回清零后印历史出口 / 两者皆零判据回 nil（⚠️ 宿主是目录性表面 ⇒ 行恒在、右格不印数）。⚠️ 守的是**入口本身**：那一行是 `ExpenseClaimView` 全仓
//     唯一的构造点，闸门写窄一格 = 整页失联。
//     ⚠️ 2026-09-12 补一条**带库**的读者：C 案让同一档里多出一族负数行，
//     而右边那格印的是「垫过几次」——「已回款 · N 笔」⛔ 不许把回款行也数进去。
//
//  ## ⚠️ 两条环境事实（⛔ 别怀疑测试本身）
//
//  · 写入路径入口那道 `SharedModelContainer.shared.isDegraded` 守卫会在测试进程里
//    初始化那个单例（在测试宿主沙盒里开真磁盘库）。**模拟器测试宿主里这一步成功、
//    守卫放行**（碑与 `LogWalletTransactionSaveTests` 逐字相同）；哪天换了跑法全挂在
//    `databaseUnavailable` 上，先查这里。
//  · 那道降级守卫**本身**在 in-memory 容器上驱动不了（改不动单例的状态），
//    这个文件测不到它 —— 它由数据层自己的 guard 负责，⛔ 别以为这里绿了就等于它在
//    （同 `MerchantHistoryRecategorizeTests` 那条）。
//
//  ⚠️ UserDefaults 一律注入；⚠️ 零 `import FoundationModels`。
//

import Testing
import Foundation
import SwiftData
@testable import finance

// MARK: - 脚手架

private func makeDefaults(_ label: String = #function) -> UserDefaults {
    let suite = "ExpenseClaimTests.\(label).\(UUID().uuidString)"
    UserDefaults.standard.removePersistentDomain(forName: suite)
    return UserDefaults(suiteName: suite)!
}

private func dropDefaults(_ defaults: UserDefaults) {
    // v7（T）：模块开关是 shim（`ModuleToggle.isOn` 不读 defaults）、语言跟系统 —— 1.0 那几个键都不存在了；
    // 套件名每个用例一份（`makeDefaults`），用完整份删掉。
    for name in defaults.dictionaryRepresentation().keys { defaults.removeObject(forKey: name) }
}

@MainActor
private func makeManager(_ defaults: UserDefaults = makeDefaults()) throws -> TransactionManager {
    let schema = Schema(versionedSchema: StreetSchemaV1.self)
    let container = try ModelContainer(
        for: schema,
        configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    return TransactionManager(context: ModelContext(container), defaults: defaults)
}

/// 「当月某一天」—— 全部断言锚在同一个自然月里。
/// ⛔ 别用 `Date()`：跨月那一秒跑测试会得到一本分在两个月里的账，
/// 而这一族有四条断言读的正是**本月合计**（照 `SpendingBasisTests.anchorDay` 那条）。
@MainActor
private func anchorDay(_ offset: Int = 0) -> Date {
    let monthStart = TransactionManager.monthRange(of: Date()).start
    return Calendar.current.date(byAdding: .day, value: offset, to: monthStart)!
}

/// 记一笔垫付。返回那一行（大部分断言都要拿着它往下走）。
@MainActor
@discardableResult
private func putClaim(_ m: TransactionManager,
                      _ amount: Double,
                      _ currency: String = "GBP",
                      merchant: String = "差旅垫付",
                      category: String = "交通",
                      offset: Int = 0,
                      settledAt: Date? = nil) throws -> Transaction {
    try m.save(amount: amount, currency: currency, merchant: merchant,
               date: anchorDay(offset), category: category,
               allowDuplicate: true,
               entryKind: LedgerEntryKind.reimbursable.rawValue,
               settledAt: settledAt).transaction
}

/// 记一笔普通消费（对照组：合计里那个「不该动的数」）。
@MainActor
@discardableResult
private func putPlain(_ m: TransactionManager,
                      _ amount: Double,
                      _ currency: String = "GBP",
                      merchant: String = "Pret",
                      offset: Int = 0) throws -> Transaction {
    try m.save(amount: amount, currency: currency, merchant: merchant,
               date: anchorDay(offset), category: "餐饮",
               allowDuplicate: true).transaction
}

/// 本月某币种的合计（⛔ 不跨币种）。`nil` = 这个币种这个月一笔计入的账都没有。
@MainActor
private func monthTotal(_ m: TransactionManager, _ code: String = "GBP") -> Double? {
    m.monthTotals(inMonthOf: anchorDay()).first { $0.currency == code }?.total
}

/// 库里全部的行（回款那一行是**新长出来的**，所以断言常常要数行数）。
@MainActor
private func allRows(_ m: TransactionManager) throws -> [Transaction] {
    try m.context.fetch(FetchDescriptor<Transaction>())
}

// MARK: - ① `settlement` 纯函数（C 案的全部算术）

struct ExpenseClaimSettlementTests {

    /// 没展开那个框 = 全额回款 ⇒ 回款额就是**垫付额本身**。
    /// ⭐ 这是**绝大多数**回款的形状。
    /// ⚠️ 这一条 2026-09-12 从 `.full` 换成 `.repay(100)`：C 案下「全额」不再是
    /// 「账本形状一个字节不变」，而是「记一行 −100 把它抵回去」。
    @Test("实收没填 = 全额回款 ⇒ 回款额 = 垫付额")
    func omittedReceiptRepaysInFull() {
        #expect(ExpenseClaimLedger.settlement(claimed: 100, received: nil,
                                              currency: "GBP") == .repay(100))
        // ⭐ 这一支**也要取一次整**（⛔ 别原样回传 `claimed`）：屏幕上那一行是取整后的，
        //    原样回传会把一个没取过整的 Double 写进账本。
        //    ⚠️ 上面那三个 100 全是已经取整的数 ⇒ 摘掉那次取整它们照旧绿；
        //    JPY 的最小单位是 1 元，100.4 于是是这条判据唯一会红的形状。
        #expect(ExpenseClaimLedger.settlement(claimed: 100.4, received: nil,
                                              currency: "JPY") == .repay(100))
        #expect(ExpenseClaimLedger.settlement(claimed: 33.335, received: nil,
                                              currency: "GBP") == .repay(33.34))
    }

    /// ⭐ 垫付额取整之后不足一个最小单位（`0.004 GBP` ⇒ 0）：与实收 0 同一条理由 ——
    /// **只归档**。⚠️ 它不是一次失败：那一行要记的会是 `−0.00`，而 `save` 的
    /// `amount != 0` 守卫会当场抛，屏幕上就成了「没能保存」——
    /// 而用户按下去的是一次**合法**的「已回款」（2026-09-12 终验补的那一格）。
    ///
    /// ⚠️⚠️ **后两条钉的是那道守卫该站在哪儿**：它收在 `received == nil` 那一支**里面**。
    /// 把它提到函数开头（终验第一版就是那样）会让同一行上的硬边界①（超额回款拒）
    /// 与②（负实收拒）**结构上再也触发不了** —— 一次「实收 30」会被当成「只归档」
    /// 静默吞掉，屏幕上再没有那句点名的拒绝。⛔ 别为了「少一层缩进」把它挪回去。
    @Test("垫付额不足一个最小单位：只归档，⛔ 不抛错；但两条硬边界照旧把门")
    func subMinorUnitClaimIsArchiveOnly() {
        #expect(ExpenseClaimLedger.settlement(claimed: 0.004, received: nil,
                                              currency: "GBP") == .markOnly)
        #expect(ExpenseClaimLedger.settlement(claimed: 0.4, received: nil,
                                              currency: "JPY") == .markOnly)
        // 展开了实收框、实收也不足一个最小单位 ⇒ 同一个答案（这一条走的是
        // `receivedMinor > 0` 那道闸，⛔ 不是上面那一支）。
        #expect(ExpenseClaimLedger.settlement(claimed: 0.004, received: 0.004,
                                              currency: "GBP") == .markOnly)
        // ⭐ 会红的两格：守卫一旦提前，这两条都会变成 `.markOnly`。
        #expect(ExpenseClaimLedger.settlement(claimed: 0.004, received: 30,
                                              currency: "GBP") == .refused(.overpaid))
        #expect(ExpenseClaimLedger.settlement(claimed: 0.004, received: -50,
                                              currency: "GBP") == .refused(.negativeReceipt))
    }

    @Test("实收 == 垫付 ⇒ 回款额 = 垫付额")
    func equalReceiptRepaysInFull() {
        #expect(ExpenseClaimLedger.settlement(claimed: 100, received: 100,
                                              currency: "GBP") == .repay(100))
    }

    /// 回款额 = **实收本身**（正数）。⚠️ 2026-09-12 之前这一格答的是「垫付 − 实收」
    /// （差额），⛔ 别照旧数核：少回来的那一段今天**不进任何一行**，它留在支出里。
    @Test("实收少了：回款额就是实收，⛔ 不是差额")
    func receiptBecomesTheRepayment() {
        #expect(ExpenseClaimLedger.settlement(claimed: 100, received: 60,
                                              currency: "GBP") == .repay(60))
        #expect(ExpenseClaimLedger.settlement(claimed: 12.34, received: 12.00,
                                              currency: "GBP") == .repay(12.00))
    }

    /// ⭐⭐ **硬边界④的前半**：实收 = 0 是「报了但一分没给」——
    /// 仍然结清，但**一行都不记**（垫出去的钱原样留在支出里）。
    /// ⛔ 它不是「不报了」（那是另一个动作，改的是档位不是结清时刻）。
    /// ⚠️ 2026-09-12 之前这一格答的是 `.shortfall(100)`（补一整笔普通支出）——
    /// 垫付改成计入之后那条路会**双记**同一笔钱。
    @Test("实收 0 = 报了但一分没给：⛔ 一行都不记")
    func zeroReceiptLogsNothing() {
        #expect(ExpenseClaimLedger.settlement(claimed: 100, received: 0,
                                              currency: "GBP") == .markOnly)
    }

    /// ⭐⭐ **硬边界①**：实收 > 垫付 = 收入，这本账不记收入。
    /// C 案下它还会更糟：回款行比垫付行还大 ⇒ 那个月凭空多出一笔**负支出**。
    @Test("超额回款：拒绝")
    func overpaidIsRefused() {
        #expect(ExpenseClaimLedger.settlement(claimed: 100, received: 120,
                                              currency: "GBP") == .refused(.overpaid))
        // 只多一分也算超额 —— ⛔ 别给「差不多」留缝。
        #expect(ExpenseClaimLedger.settlement(claimed: 100, received: 100.01,
                                              currency: "GBP") == .refused(.overpaid))
    }

    /// **硬边界②**：「收到 −50」不是一句有意义的话。
    @Test("实收是负数：拒绝")
    func negativeReceiptIsRefused() {
        #expect(ExpenseClaimLedger.settlement(claimed: 100, received: -50,
                                              currency: "GBP") == .refused(.negativeReceipt))
    }

    /// 非有限数（输入框里能打出来的东西不止数字）。
    @Test("实收是 NaN / 无穷：拒绝")
    func nonFiniteReceiptIsRefused() {
        #expect(ExpenseClaimLedger.settlement(claimed: 100, received: .nan,
                                              currency: "GBP") == .refused(.negativeReceipt))
        #expect(ExpenseClaimLedger.settlement(claimed: 100, received: .infinity,
                                              currency: "GBP") == .refused(.negativeReceipt))
    }

    /// 一笔**退款**被标成了垫付：「回来了多少」在那一行上没有意义 ——
    /// 只给「整笔确认」= 只归档。⛔ 这不是错误，是**这一行不适用实收框**
    /// （UI 上那个框根本不出现）。
    /// ⚠️ 2026-09-12 之前这一档是一条叫 `notApplicableToRefund` 的**拒绝**，
    /// 今天并进了 `.markOnly` —— 那一行本来就归档得了，把它报成一次失败是假话。
    @Test("负数垫付行（退款）：只归档，⛔ 一行都不记")
    func refundClaimRowIsArchiveOnly() {
        #expect(ExpenseClaimLedger.settlement(claimed: -5, received: 0,
                                              currency: "GBP") == .markOnly)
        // 没展开实收框那一支同样只归档（那一行也是要能结清的）。
        #expect(ExpenseClaimLedger.settlement(claimed: -5, received: nil,
                                              currency: "GBP") == .markOnly)
    }

    /// ⭐⭐ **这一条挡的是账本里那一行回款少一分**：
    /// 比较与取整在最小单位整数上做，浮点尾巴不改变回款额。
    @Test("浮点尾巴不改变回款额")
    func floatingPointTailDoesNotMoveTheRepayment() {
        #expect(ExpenseClaimLedger.settlement(claimed: 100, received: 99.999_999,
                                              currency: "GBP") == .repay(100))
        #expect(ExpenseClaimLedger.settlement(claimed: 0.1 + 0.2, received: 0.3,
                                              currency: "GBP") == .repay(0.30))
    }

    /// 同一条在**零小数位币种**上的极端形态（JPY 的最小单位是 1 元）：
    /// 比最小单位还小的差额收敛成「全额回款」。
    @Test("零小数位币种：次最小单位的差额收敛成全额回款")
    func zeroDecimalCurrencyCollapsesSubUnitDifference() {
        #expect(ExpenseClaimLedger.settlement(claimed: 100, received: 99.6,
                                              currency: "JPY") == .repay(100))
        // 真差一个最小单位时，回款额就是那个实收。
        #expect(ExpenseClaimLedger.settlement(claimed: 100, received: 99,
                                              currency: "JPY") == .repay(99))
    }

    /// 币种码不归一时（`gbp ` / `GBP`）算出来的回款额必须一样 ——
    /// 取整位数是**币种的属性**，认错币种就等于认错位数。
    @Test("币种码归一：大小写与空格不改变结果")
    func currencyCodeIsNormalized() {
        #expect(ExpenseClaimLedger.settlement(claimed: 100, received: 99.6,
                                              currency: " jpy ") == .repay(100))
    }
}

// MARK: - ② 分桶（⭐ 每一条都喂双币种）

@MainActor
struct ExpenseClaimBucketTests {

    /// 待办 / 已归档的分段判据是**唯一那一条**：`settledAt == nil`。
    @Test("待回款与已回款按 settledAt 分段")
    func outstandingAndSettledSplitOnSettledAt() throws {
        let m = try makeManager()
        let due = try putClaim(m, 100)
        _ = try putClaim(m, 50, merchant: "客户午餐", settledAt: Date())

        let rows = try allRows(m)
        #expect(ExpenseClaimLedger.outstanding(rows).map(\.persistentModelID) == [due.persistentModelID])
        #expect(ExpenseClaimLedger.settled(rows).count == 1)
        #expect(ExpenseClaimLedger.settled(rows).first?.merchant == "客户午餐")
    }

    /// ⭐⭐ **永不跨币种求和**（宪章⑨）：两个币种 = 两桶，⛔ 不是一个 150。
    @Test("双币种：两桶，各自求和")
    func bucketsNeverSumAcrossCurrencies() throws {
        let m = try makeManager()
        _ = try putClaim(m, 100, "GBP")
        _ = try putClaim(m, 30, "GBP", merchant: "打车")
        _ = try putClaim(m, 50, "EUR", merchant: "巴黎住宿")

        let buckets = ExpenseClaimLedger.buckets(ExpenseClaimLedger.outstanding(try allRows(m)))
        #expect(buckets.count == 2, "两个币种被折成了一桶 —— 那是一次跨币种求和")
        #expect(buckets.map(\.currency) == ["EUR", "GBP"], "桶序不确定，页头几行会跳")
        #expect(buckets.first { $0.currency == "GBP" }?.total == 130)
        #expect(buckets.first { $0.currency == "GBP" }?.count == 2)
        #expect(buckets.first { $0.currency == "EUR" }?.total == 50)
        #expect(buckets.first { $0.currency == "EUR" }?.count == 1)
    }

    /// 桶里那一批账**直接喂钻取页**（⛔ 钻取页不再查一遍库），
    /// 所以每桶的 `items` 必须只有它自己那个币种的行。
    @Test("桶里的 items 只有本币种的行")
    func bucketItemsAreSingleCurrency() throws {
        let m = try makeManager()
        _ = try putClaim(m, 100, "GBP")
        _ = try putClaim(m, 50, "EUR", merchant: "巴黎住宿")

        for bucket in ExpenseClaimLedger.buckets(try allRows(m)) {
            #expect(bucket.items.allSatisfy { $0.currencyCode == bucket.currency },
                    "\(bucket.currency) 那一桶里混进了别的币种 —— 钻取页会跨币种求和")
        }
    }

    /// 退款（负数）垫付行进的是**净额**，⛔ 别 `abs()`
    /// （那会让「垫了 100、退回 30」显示成待回 130）。
    @Test("负数行折进净额，不取绝对值")
    func refundsFoldIntoNet() throws {
        let m = try makeManager()
        _ = try putClaim(m, 100)
        _ = try putClaim(m, -30, merchant: "差旅垫付退款")

        let buckets = ExpenseClaimLedger.buckets(try allRows(m))
        #expect(buckets.first?.total == 70)
        #expect(buckets.first?.count == 2)
    }

    /// ⭐ **「不认识的档位串谁都不是」**（R-M0 裁定 B）：一份来自更新版本的备份带着
    /// 这一版没有的档位时，它⛔ 不许被当成垫付 —— 否则这一页会把别的模块的账列出来。
    @Test("不认识的档位串不是垫付")
    func unknownKindIsNotAClaim() throws {
        let m = try makeManager()
        _ = try m.save(amount: 7, currency: "GBP", merchant: "来自未来的备份",
                       date: anchorDay(), category: "其他",
                       allowDuplicate: true, entryKind: "someFutureKind")
        _ = try m.save(amount: 200, currency: "GBP", merchant: "张三",
                       date: anchorDay(), category: "其他",
                       allowDuplicate: true, entryKind: LedgerEntryKind.loanOut.rawValue)

        let rows = try allRows(m)
        #expect(ExpenseClaimLedger.outstanding(rows).isEmpty,
                "别的档位（或未来的档位）漏进了报销这一页")
        #expect(ExpenseClaimLedger.isClaim("someFutureKind") == false)
        #expect(ExpenseClaimLedger.isClaim(nil) == false)
    }

    /// 英文侧的名词与单复数是**英文自己的事**（中文侧传裸整数）。
    @Test("entries 单复数")
    func entryCountENPlural() {
        #expect(ExpenseClaimLedger.entryCountEN(1) == "1 entry")
        #expect(ExpenseClaimLedger.entryCountEN(2) == "2 entries")
        #expect(ExpenseClaimLedger.entryCountEN(0) == "0 entries")
    }
}

// MARK: - ③ 状态机四态 + 写入路径

@MainActor
struct ExpenseClaimWriteTests {

    /// ⭐ **四态一趟走完**：普通 → 垫付 → 已回款 → 撤销回垫付。
    @Test("状态机四态：plain → 垫付 → 已回款 → 撤销回垫付")
    func stateMachineFourStates() throws {
        let m = try makeManager()
        let row = try putPlain(m, 100, merchant: "客户晚餐")
        #expect(row.entryKind == nil)

        try m.setClaimMark(row)
        #expect(ExpenseClaimLedger.isClaim(row.entryKind))
        #expect(row.settledAt == nil, "标垫付顺手写了结清时刻")

        // ⚠️ `now` 锚在同一个自然月里（⛔ 别用 `Date()`）：回款行的日期就是它，
        //    跨月那一秒跑测试会得到一本分在两个月里的账（照文件头 `anchorDay` 那条）。
        let now = anchorDay(1)
        let receipt = try m.settleClaim(row, received: nil, now: now, lang: "zh-Hans")
        #expect(row.settledAt == now)
        // ⚠️ 2026-09-12 这一句翻了过来（原文是 `receipt.shortfall == nil`，理由句
        //    「全额回款不该补记任何东西」）：C 案下全额回款**也要**记一行回款，
        //    否则那笔已经计入的垫付再也抵不回去。
        let repayment = try #require(receipt.repayment, "全额回款也要记一行回款把它抵回去")

        try m.unsettleClaim(row, wroteAt: now,
                            repayment: repayment, repaymentAmount: receipt.repaymentAmount,
                            repaymentMerchant: receipt.repaymentMerchant,
                            repaymentCurrency: receipt.repaymentCurrency)
        #expect(row.settledAt == nil)
        #expect(ExpenseClaimLedger.isClaim(row.entryKind), "撤销把档位一起冲掉了")
    }

    /// ⭐⭐ **C 案的全部代价就是这一行** —— 八格逐格钉。
    /// 用户三个月后能读到的只有这一行本身，所以它的每一格都得说得出来历。
    /// ⚠️ 这一条 2026-09-12 从「全额回款不新增任何行」整条翻过来：全额那一档今天
    /// 记的是 **−100**（把垫付抵回去），⛔ 不再是「一个字节不变」。
    @Test("全额回款记一行回款：八格逐格对")
    func fullSettlementLogsARepaymentRow() throws {
        let m = try makeManager()
        let claimDay = anchorDay(3)
        let claim = try m.save(amount: 100, currency: "GBP", merchant: "差旅垫付",
                               date: claimDay, category: "交通",
                               allowDuplicate: true,
                               entryKind: LedgerEntryKind.reimbursable.rawValue).transaction
        let before = try allRows(m).count
        let now = anchorDay(5)

        let receipt = try m.settleClaim(claim, received: nil, now: now, lang: "zh-Hans")
        let back = try #require(receipt.repayment, "全额回款没记下那一行")
        #expect(try allRows(m).count == before + 1)
        #expect(receipt.repaymentAmount == 100)

        // ① 金额 = −实收（负数 = 钱回来了）
        #expect(back.amount == -100)
        // ② 币种沿用原行（v1 结构上不可能跨币种回款 —— UI 上没有币种选择器）
        #expect(back.currencyCode == "GBP")
        // ③ 日期 = **回款那一刻**（钱是那天回来的，⛔ 不是原垫付日 ——
        //    B 案差额行用原垫付日的理由「那笔钱是那天花的」在回款行上不成立）
        #expect(Calendar.current.isDate(back.date, inSameDayAs: now),
                "回款行落在了原垫付那天，而钱是确认那天回来的")
        #expect(!Calendar.current.isDate(back.date, inSameDayAs: claimDay))
        // ④ 商户沿用原行
        #expect(back.merchant == "差旅垫付")
        // ⑤ 分类沿用原行
        #expect(back.category == "交通")
        // ⑥ ⭐ **备注不许省**：它是账本里唯一解释这一行来历的东西
        #expect(back.note == ExpenseClaimLedger.repaymentNote("zh-Hans"))
        #expect(back.note?.isEmpty == false)
        // ⑦ 档位与垫付行**同一档**（方向只由符号说，⛔ 不开新档位）
        #expect(back.entryKind == LedgerEntryKind.reimbursable.rawValue,
                "回款行落成了别的档位 —— rawValue 是契约，C 案一个字都没改它")
        // v7（总纲 §7b / DATA-NOTES ⑥-1）：报销族不算花掉 —— 垫付行与回款行一样不进合计（1.0 2026-09-12 改判在 v7 作废）。
        #expect(!back.countsTowardSpending, "v7 里回款行与垫付行同档，不进花掉的合计")
        // ⑧ 结清时刻 = 垫付行那一个（撤销凭据靠它认人）
        #expect(back.settledAt == now)
        #expect(claim.settledAt == now)
    }

    /// 实收少了：回款行是 **−实收**，⛔ **没有第二行**
    /// （少回来的那一段原样留在支出里 —— C 案取代 B 案的那一格）。
    @Test("实收 88：回款行 −88，⛔ 没有第二行")
    func partialReceiptLogsOneRowOnly() throws {
        let m = try makeManager()
        let claim = try putClaim(m, 100)
        let before = try allRows(m).count

        let receipt = try m.settleClaim(claim, received: 88, lang: "zh-Hans")
        let back = try #require(receipt.repayment, "实收少了却没记回款行")
        #expect(receipt.repaymentAmount == 88)
        #expect(back.amount == -88)
        #expect(try allRows(m).count == before + 1,
                "账本里多了第二行 —— B 案那条补差额的路已经作废了")
    }

    /// 实收 = 0（「报了但一分没给」）：**零新行**，只写结清时刻。
    /// ⚠️ 这一条 2026-09-12 整条翻过来（原来钉的是「差额行绕过幂等守卫真的长出来」）：
    /// 垫付改成计入之后，再补一整笔就是**双记**同一笔钱。
    @Test("实收 0：只归档，账本形状一个字节不变")
    func zeroReceiptWritesNoRow() throws {
        let m = try makeManager()
        let claim = try putClaim(m, 100)
        let before = try allRows(m).count

        let receipt = try m.settleClaim(claim, received: 0, lang: "zh-Hans")
        #expect(receipt.repayment == nil)
        #expect(receipt.repaymentAmount == nil)
        #expect(claim.settledAt != nil, "实收 0 仍然是一次结清（它不是「不报了」）")
        #expect(try allRows(m).count == before,
                "「报了但一分没给」凭空多了一行账 —— 那笔钱本来就还在支出里")
    }

    /// ⭐⭐ 回款那一行的分类**⛔ 不许被一条商户规则改写**（2026-09-12 终验补的读者）。
    ///
    /// ⚠️⚠️ **这一条的全部价值在「哨兵 + 顺序」两件事上**：
    /// · 闸在 `save` 里是 `if consultsMerchantRules, finalCategory == nil || finalCategory == "Uncategorized"`
    ///   ⇒ 垫付行分类是**真分类**时那道闸根本不判 —— 拿「交通」当夹具会得到一道
    ///   **永远绿的门**（摘掉 `consultsMerchantRules: false` 也照旧绿）。
    ///   ⇒ 垫付行必须落**哨兵**，这样摘掉那个实参当场红。
    /// · 规则必须建在垫付行**之后**：建在之前那一行自己就先被归成「餐饮」了，
    ///   期望值与实际值一起变，又是一道永远绿的门（逐字同 `IOUTests` 门 A 那条）。
    /// ⚠️ 第二段是简报点名的那个形状（垫付行是真分类「交通」）—— 它钉的是
    ///   「回款行的分类逐字沿用垫付行」，⛔ 不是那道闸。
    @Test("回款行的分类⛔ 不许被一条商户规则改写")
    func repaymentRowNeverConsultsMerchantRules() throws {
        let m = try makeManager()
        // ① 哨兵分类那一档：这才是那道闸唯一会红的形状。
        let sentinel = try putClaim(m, 100, category: "Uncategorized")
        #expect(sentinel.category == "Uncategorized", "夹具没落成哨兵 —— 那这条就是永远绿的门")
        // 用户后来在分类规则页手写了一条「差旅垫付 → 餐饮」。
        try m.upsertRule(merchant: "差旅垫付", category: "餐饮")

        let receipt = try m.settleClaim(sentinel, received: nil, now: anchorDay(1), lang: "zh-Hans")
        #expect(try #require(receipt.repayment).category == "Uncategorized",
                "回款行被一条商户规则静默归进了餐饮 —— `consultsMerchantRules` 那道闸没生效")

        // ② 垫付行带真分类时，回款行**逐字沿用**它（一次回款与它抵的那笔垫付落在同一格里）。
        let real = try putClaim(m, 50, merchant: "差旅垫付", category: "交通")
        let second = try m.settleClaim(real, received: nil, now: anchorDay(2), lang: "zh-Hans")
        #expect(try #require(second.repayment).category == "交通")
    }

    /// 幂等：**已结清的不再动**（⛔ 别把结清时刻冲成「刚才」）。
    @Test("确认两次：第二次拒绝，且不改结清时刻")
    func settlingTwiceIsRefused() throws {
        let m = try makeManager()
        let claim = try putClaim(m, 100)
        let first = Date(timeIntervalSince1970: 1_770_000_000)
        try m.settleClaim(claim, received: nil, now: first, lang: "zh-Hans")

        #expect(throws: ExpenseClaimLedger.Refusal.alreadySettled) {
            try m.settleClaim(claim, received: nil, now: Date(), lang: "zh-Hans")
        }
        #expect(claim.settledAt == first, "第二次确认把结清时刻冲掉了")
    }

    /// 档位被别处改过了（这一行已经不是垫付）。
    @Test("对着非垫付行确认：拒绝")
    func settlingNonClaimIsRefused() throws {
        let m = try makeManager()
        let plain = try putPlain(m, 40)
        #expect(throws: ExpenseClaimLedger.Refusal.notAClaim) {
            try m.settleClaim(plain, received: nil, lang: "zh-Hans")
        }
    }

    /// 超额回款在**写入路径上**也拒（⛔ 不只是纯函数里拒），
    /// 且**一个字节都没落库** —— 否则会留下「结清了但没补记」的半截状态。
    @Test("超额回款：写入路径拒绝且什么都没改")
    func overpaidWriteChangesNothing() throws {
        let m = try makeManager()
        let claim = try putClaim(m, 100)
        let before = try allRows(m).count

        #expect(throws: ExpenseClaimLedger.Refusal.overpaid) {
            try m.settleClaim(claim, received: 150, lang: "zh-Hans")
        }
        #expect(claim.settledAt == nil, "被拒的确认仍然写了结清时刻")
        #expect(try allRows(m).count == before)
    }

    /// 「不报了」= 档位回 nil，这一行变回普通消费。
    /// ⚠️ ⛔ 只碰档位那一格（`createdAt` 上锚着 60 秒幂等守卫）。
    @Test("不报了：档位回 nil，只碰那一格")
    func clearClaimMarkTouchesOnlyTheKind() throws {
        let m = try makeManager()
        let claim = try putClaim(m, 100)
        let created = claim.createdAt
        let date = claim.date

        try m.clearClaimMark(claim)
        #expect(claim.entryKind == nil)
        #expect(claim.createdAt == created, "顺手改了记账时刻 —— 幂等守卫锚在它上面")
        #expect(claim.date == date)
        #expect(claim.settledAt == nil)
    }

    /// 回款那一行的币种**只能**来自原垫付行 ——
    /// 这就是「v1 拒绝跨币种回款」在代码里的落点（UI 上没有币种选择器，
    /// 所以这一条的反面根本表达不出来）。
    @Test("回款行的币种只来自原垫付行")
    func repaymentInheritsClaimCurrency() throws {
        let m = try makeManager()
        let claim = try putClaim(m, 100, "EUR", merchant: "巴黎住宿")
        let receipt = try m.settleClaim(claim, received: 70, lang: "zh-Hans")
        #expect(receipt.repayment?.currencyCode == "EUR")
        #expect(receipt.repayment?.amount == -70)
        #expect(receipt.repaymentAmount == 70)
    }

    /// 备注的语言按**写下的那一刻**冻结（同种子分类那条单向门）——
    /// 备注是用户数据，改语言不该去改写已经存进去的字。
    @Test("回款备注按写下那一刻的语言冻结")
    func repaymentNoteFreezesLanguage() throws {
        let m = try makeManager()
        let claim = try putClaim(m, 100)
        let receipt = try m.settleClaim(claim, received: 40, lang: "en")
        #expect(receipt.repayment?.note == ExpenseClaimLedger.repaymentNote("en"))
        #expect(receipt.repayment?.note != ExpenseClaimLedger.repaymentNote("zh-Hans"))
    }
}

// MARK: - ④ 撤销凭据

@MainActor
struct ExpenseClaimUndoTests {

    /// 判据只有一条：**那一下写进去的值现在还原封不动**。
    @Test("结清凭据：值被动过就失效")
    func settleCredentialDiesWhenValueMoved() {
        let wrote = Date(timeIntervalSince1970: 1_770_000_000)
        #expect(ExpenseClaimLedger.settleCredentialIsValid(currentSettledAt: wrote, wroteAt: wrote))
        // 别处又结清了一次 / 导入了一份备份
        #expect(!ExpenseClaimLedger.settleCredentialIsValid(
            currentSettledAt: wrote.addingTimeInterval(1), wroteAt: wrote))
        // 已经被撤销过了
        #expect(!ExpenseClaimLedger.settleCredentialIsValid(currentSettledAt: nil, wroteAt: wrote))
    }

    /// 「不报了」那一下写进去的是**空档位**，所以判据是「现在还是普通消费」。
    /// ⭐ 走 `LedgerQueryKind.plain.matches` 而不是 `== nil`：
    /// 一份来自更新版本的备份把这一行改成了未来的某一档时，撤销必须自己失效。
    @Test("不报了的凭据：不认识的档位串也让它失效")
    func dropCredentialDiesOnUnknownKind() {
        #expect(ExpenseClaimLedger.dropCredentialIsValid(currentKind: nil))
        #expect(!ExpenseClaimLedger.dropCredentialIsValid(
            currentKind: LedgerEntryKind.reimbursable.rawValue))
        #expect(!ExpenseClaimLedger.dropCredentialIsValid(currentKind: "someFutureKind"))
    }

    /// 回款那一行「还是我们刚写下的那一行吗」—— **六格全对才算数**
    /// （档位 / 结清时刻 / 商户 / 日期 / 币种 / 金额，逐字照
    /// `IOUSettleLedger.repaymentIsPristine`）。
    /// ⚠️ 2026-09-12 之前它是 `shortfallIsPristine` 的三格（金额 / 普通消费 / 未结清）——
    /// 回款行**本身就是已结清的本档行**，那三格在它身上一条都不成立。
    @Test("回款行的原封判据：六格全对才算数")
    func repaymentPristineNeedsAllSix() {
        let stamped = Date(timeIntervalSince1970: 1_770_000_000)
        func pristine(amount: Double = -60,
                      rawKind: String? = LedgerEntryKind.reimbursable.rawValue,
                      settledAt: Date? = Date(timeIntervalSince1970: 1_770_000_000),
                      merchant: String = "差旅垫付",
                      date: Date = Date(timeIntervalSince1970: 1_770_000_000),
                      currency: String = "GBP") -> Bool {
            ExpenseClaimLedger.repaymentIsPristine(
                amount: amount, rawKind: rawKind, settledAt: settledAt,
                merchant: merchant, date: date, currency: currency,
                expected: 60, expectedMerchant: "差旅垫付",
                expectedCurrency: "GBP", stampedAt: stamped)
        }
        #expect(pristine())
        // ① 金额被用户改过
        #expect(!pristine(amount: -99))
        // ② 档位被改掉了（⛔ 不认识的串也不算 —— 判据走 `LedgerQueryKind.reimbursable.matches`）
        #expect(!pristine(rawKind: nil))
        #expect(!pristine(rawKind: "someFutureKind"))
        #expect(!pristine(rawKind: LedgerEntryKind.loanOut.rawValue))
        // ③ 结清时刻被别处动过
        #expect(!pristine(settledAt: stamped.addingTimeInterval(1)))
        #expect(!pristine(settledAt: nil))
        // ④ 商户被改嫁到别人名下
        #expect(!pristine(merchant: "李四"))
        // ⑤ 日期被改过。⚠️ 2026-09-12 终验起比的是 `==`、**没有容差**
        //    （亚秒被截掉的凭据在 ③ 那一格就被挡住了，那条 1 秒容差一天也没生效过 ——
        //     整段理由在 `repaymentIsPristine` 上，`IOUSettleLedger` 同批同改）。
        #expect(!pristine(date: stamped.addingTimeInterval(120)))
        #expect(!pristine(date: stamped.addingTimeInterval(0.4)),
                "日期那一格还留着容差 —— 它保护不了任何东西，却让碑上多一句假话")
        // ⑥ 币种被改过
        #expect(!pristine(currency: "EUR"))
        // 币种码归一：大小写与空格不算「被改过」
        #expect(pristine(currency: " gbp "))
    }

    /// ⭐⭐ **撤销必须把回款那一行一起删掉**：留着它 = 账回到待办段、而那笔回款
    /// 还在把这个月的支出往下压，用户再确认一次就是**双抵**。
    /// ⚠️ 2026-09-12 之前这一条的中段期望是 `baseline + 40`（差额进合计）——
    /// C 案下回款是**减项**，中段期望换成 `baseline − 60`。
    @Test("撤销把回款行一起删掉，合计回到原样")
    func undoDeletesTheRepaymentRow() throws {
        let m = try makeManager()
        _ = try putPlain(m, 25)                       // 对照组：这个数一格都不许动
        let claim = try putClaim(m, 100)
        let baseline = monthTotal(m)
        // v7（总纲 §7b / DATA-NOTES ⑥-1）：报销族不算花掉 ⇒ 只有那 25（1.0 2026-09-12 改判后这里是 125）。
        #expect(baseline == 25, "v7：垫付行不进花掉的合计")
        let rowsBefore = try allRows(m).count

        // ⚠️ `now` 锚在同一个自然月里（⛔ 别用 `Date()`）：回款行的日期就是它。
        let now = anchorDay(1)
        let receipt = try m.settleClaim(claim, received: 60, now: now, lang: "zh-Hans")
        #expect(try allRows(m).count == rowsBefore + 1)
        #expect(monthTotal(m) == baseline, "v7：回款行同样不进花掉的合计（1.0 C 案里它把那 60 抵回去）")

        try m.unsettleClaim(claim, wroteAt: now,
                            repayment: receipt.repayment,
                            repaymentAmount: receipt.repaymentAmount,
                            repaymentMerchant: receipt.repaymentMerchant,
                            repaymentCurrency: receipt.repaymentCurrency)
        #expect(claim.settledAt == nil)
        #expect(try allRows(m).count == rowsBefore, "撤销之后回款行还在 —— 再确认一次就是双抵")
        #expect(monthTotal(m) == baseline, "撤销之后合计没回到原样")
    }

    /// ⚠️ 凭据无效时**什么都不做**并抛错 —— ⛔ 不许「删一半」。
    ///
    /// ⭐⭐ **四条腿逐条钉**（2026-09-12 终验补的，照 `IOUTests` 门 A 那条）：
    /// 上一版只改了金额那一格，于是「回款行被改嫁到另一个商户 / 币种之后按撤销，
    /// 那一行会被**静默删掉**」没有任何读者。
    /// ⚠️⚠️ **这四条腿⛔ 分不开「期望值取回执」与「期望值从垫付行现取」两种实现**：
    /// 它们动的全是**回款行**，而夹具里回款行与垫付行的商户/币种本来就相同 ⇒ 两种实现
    /// 在这四格上给出同一个答案（都拒）。真正分得开那两种实现的是下面两条
    /// （`undoSurvivesWhenTheClaimRowWasEdited` 与
    ///  `undoRefusesEvenWhenTheClaimRowWasRenamedToMatch`）——⛔ 别只留这一条就以为
    /// 「期望值取回执」有读者了。
    @Test("回款行被改过（金额 / 商户 / 日期 / 币种）：撤销整体拒绝，一行都不删")
    func undoRefusesWhenRepaymentWasEdited() throws {
        for leg in ["amount", "merchant", "date", "currency"] {
            let m = try makeManager()
            let claim = try putClaim(m, 100)
            let now = anchorDay(1)
            let receipt = try m.settleClaim(claim, received: 60, now: now, lang: "zh-Hans")
            let back = try #require(receipt.repayment)
            let rowsAfterSettle = try allRows(m).count

            // 用户手动动了那一行的某一格 —— 那是他后来的明确表态。
            switch leg {
            case "amount":   back.amount = -99
            case "merchant": back.merchant = "李四"
            case "date":     back.date = now.addingTimeInterval(86_400)
            default:         back.currencyCode = "EUR"
            }

            #expect(throws: ExpenseClaimLedger.Refusal.alreadySettled) {
                try m.unsettleClaim(claim, wroteAt: now,
                                    repayment: back,
                                    repaymentAmount: receipt.repaymentAmount,
                                    repaymentMerchant: receipt.repaymentMerchant,
                                    repaymentCurrency: receipt.repaymentCurrency)
            }
            if try allRows(m).count != rowsAfterSettle {
                Issue.record("「\(leg)」那一格被改过，撤销却把那一行删掉了")
            }
            if claim.settledAt != now {
                Issue.record("「\(leg)」那一格被改过，撤销被拒却把结清时刻清了")
            }
        }
    }

    /// ⭐⭐ **期望值是「写下去那一刻的快照」** —— 垫付行**后来**被改过⛔ 不该让撤销失效。
    ///
    /// 这是 `unsettleClaim` 里 `expectedMerchant` / `expectedCurrency` 取**回执**
    /// 而不是 `claim.merchant` / `claim.currencyCode` 的那一格会红读者：
    /// 换回「从垫付行现取」，这两条腿当场变成误拒 —— 用户只是把垫付行改嫁到别处
    /// （回款行一格没动），撤销条却按不动了，那一行回款永远留在账本里往下压支出。
    @Test("垫付行被改嫁（商户 / 币种）之后撤销仍须成功：期望值取的是回执")
    func undoSurvivesWhenTheClaimRowWasEdited() throws {
        for leg in ["merchant", "currency"] {
            let m = try makeManager()
            let claim = try putClaim(m, 100)
            let now = anchorDay(1)
            let receipt = try m.settleClaim(claim, received: 60, now: now, lang: "zh-Hans")
            let rowsAfterSettle = try allRows(m).count

            // 用户把**垫付行**改嫁到别处 —— 回款行一格都没动。
            switch leg {
            case "merchant": claim.merchant = "改嫁后的商户"
            default:         claim.currencyCode = "EUR"
            }

            try m.unsettleClaim(claim, wroteAt: now,
                                repayment: receipt.repayment,
                                repaymentAmount: receipt.repaymentAmount,
                                repaymentMerchant: receipt.repaymentMerchant,
                                repaymentCurrency: receipt.repaymentCurrency)
            if claim.settledAt != nil {
                Issue.record("「\(leg)」这条腿上撤销被误拒了：结清时刻还在")
            }
            if try allRows(m).count != rowsAfterSettle - 1 {
                Issue.record("「\(leg)」这条腿上回款行没被删掉")
            }
        }
    }

    /// ⭐⭐ 阴性对照（上一条的反面）：用户把**回款行**改嫁给李四、又顺手把**垫付行**
    /// 也改成李四 —— 「期望值从垫付行现取」的那一版会在这里**放行**，
    /// 把用户刚改过的那一行**静默删掉**。今天期望值是回执里的「差旅垫付」⇒ 整体拒绝。
    @Test("回款行改嫁 + 垫付行跟着改成同一个名字：撤销仍整体拒绝")
    func undoRefusesEvenWhenTheClaimRowWasRenamedToMatch() throws {
        let m = try makeManager()
        let claim = try putClaim(m, 100)
        let now = anchorDay(1)
        let receipt = try m.settleClaim(claim, received: 60, now: now, lang: "zh-Hans")
        let back = try #require(receipt.repayment)
        let rowsAfterSettle = try allRows(m).count

        back.merchant = "李四"
        claim.merchant = "李四"

        #expect(throws: ExpenseClaimLedger.Refusal.alreadySettled) {
            try m.unsettleClaim(claim, wroteAt: now,
                                repayment: back,
                                repaymentAmount: receipt.repaymentAmount,
                                repaymentMerchant: receipt.repaymentMerchant,
                                repaymentCurrency: receipt.repaymentCurrency)
        }
        #expect(try allRows(m).count == rowsAfterSettle,
                "撤销被拒，却把用户改过的那一行删掉了")
        #expect(claim.settledAt == now, "撤销被拒却把结清时刻清了")
    }

    /// 结清时刻被别处动过时也整体拒绝（时光倒流那一格）。
    @Test("结清时刻被动过：撤销拒绝")
    func undoRefusesWhenSettledAtMoved() throws {
        let m = try makeManager()
        let claim = try putClaim(m, 100)
        let now = anchorDay(1)
        let receipt = try m.settleClaim(claim, received: nil, now: now, lang: "zh-Hans")
        claim.settledAt = now.addingTimeInterval(60)

        #expect(throws: ExpenseClaimLedger.Refusal.alreadySettled) {
            try m.unsettleClaim(claim, wroteAt: now,
                                repayment: receipt.repayment,
                                repaymentAmount: receipt.repaymentAmount,
                                repaymentMerchant: receipt.repaymentMerchant,
                                repaymentCurrency: receipt.repaymentCurrency)
        }
    }
}

// MARK: - ⑤ 合计口径（口径铁律①与②的实拍）

/// ⭐ v7（T，2026-11-09）：「花掉」口径采 v7 —— 只有普通小票算支出，报销族（垫付行、回款行）一律不算
/// （总纲 §7b、DATA-NOTES ⑥-1、`LedgerEntryKind.countsTowardSpending`）。1.0 2026-09-12 的「B 同口径 / C 案」改判在 v7 作废，
/// 这一组的数字照 v7 重算；「标记不决定算术」「不报了 = 变回普通小票」这些形状断言照留。
@MainActor
struct ExpenseClaimBasisTests {

    /// v7：标成垫付 = 移出花掉的合计（130 → 30）。1.0 2026-09-12 改判后这里是「一分不动」。
    @Test("v7：标成垫付就移出花掉的合计（130 → 30）")
    func claimRowStaysInTheTotal() throws {
        let m = try makeManager()
        _ = try putPlain(m, 30)
        let row = try putPlain(m, 100, merchant: "客户晚餐")
        #expect(monthTotal(m) == 130)

        try m.setClaimMark(row)
        #expect(monthTotal(m) == 30, "v7：垫付行不算花掉")
    }

    /// v7：全额回款前后合计都是 30（垫付行与回款行都不进合计）。
    @Test("v7：全额回款前后合计都是 30")
    func fullSettlementNetsTheClaimOut() throws {
        let m = try makeManager()
        _ = try putPlain(m, 30)
        let claim = try putClaim(m, 100)
        #expect(monthTotal(m) == 30)

        // ⚠️ `now` 锚在同一个自然月里（⛔ 别吃 `settleClaim` 那个 `Date()` 默认值）：
        //    回款行的日期就是 `now`，而 `monthTotal` 锚在 `anchorDay()` 上 ——
        //    跨月那一秒跑测试时两者会分在两个月里，这个数当场变成 130。
        //    （同口径：`DealingsSpendingBasisTests` ⑥ 那条。）
        try m.settleClaim(claim, received: 100, now: anchorDay(1), lang: "zh-Hans")
        #expect(monthTotal(m) == 30, "v7：回款行不进花掉的合计")
    }

    /// v7：实收少了（88）合计照旧 30 —— 回款行与垫付行同档、都不算花掉。
    /// ⚠️ 1.0（C 案）这里是 130 − 88 = 42「少回来的 12 留在支出里」；v7 口径下那 12 不进花掉的合计
    ///    （要不要把差额落成一张普通小票是报销流程的事，v7 由 E3 `IOUEngine` 管，这里只钉 1.0 保留服务在 v7 口径下的数）。
    @Test("v7：实收 88，合计照旧 30（报销族不算花掉）")
    func partialReceiptLeavesTheGapInTheTotal() throws {
        let m = try makeManager()
        _ = try putPlain(m, 30)
        let claim = try putClaim(m, 100)
        #expect(monthTotal(m) == 30)

        // ⚠️ `now` 锚在同一个自然月里（理由同上一条）。
        try m.settleClaim(claim, received: 88, now: anchorDay(1), lang: "zh-Hans")
        #expect(monthTotal(m) == 30, "v7：回款行不进花掉的合计")
    }

    /// 「不报了」= 把垫付行变回普通小票 ⇒ v7 里它回到花掉的合计（30 → 130）。
    /// 1.0 2026-09-12 改判后这一条是「130 不变」；改判前（垫付不计入）正是 v7 这个「30 → 130」。
    @Test("v7：不报了 = 变回普通小票，回到合计（30 → 130）")
    func droppingNeverMovesTheTotal() throws {
        let m = try makeManager()
        _ = try putPlain(m, 30)
        let claim = try putClaim(m, 100)
        #expect(monthTotal(m) == 30)

        try m.clearClaimMark(claim)
        #expect(monthTotal(m) == 130, "「不报了」之后那一行是普通小票，该进合计")
    }

    /// ⭐ **口径铁律②**：`settledAt` 只是归档标记，**永不参与余额计算**。
    /// 喂的正是「标记说结清了、算术说还差 40」那一格。
    ///
    /// ⭐⭐ **库里刻意是一本混库**（2026-09-12 终验补的）：`archive(_:)` 的两道过滤
    /// （`isClaim` / 已结清）上一版一条读者都没有 —— 两处调用点喂的库里**每一行**
    /// 都是已结清的本档行，把任一道过滤整条删掉，全批断言仍然逐条成立。
    /// 生产里的后果是「已回款」那一页开始列**还没回来**的垫付（页头跟着虚高）。
    /// ⇒ 这里再加一笔未结清垫付与一笔普通消费，漏掉任一道过滤当场红。
    @Test("标记说结清了、算术说还差 40：算术赢")
    func settledFlagNeverDecidesTheArithmetic() throws {
        let m = try makeManager()
        // 一笔已结清、但只收回 60 的垫付（回款那一行 −60 表达它）
        let claim = try putClaim(m, 100)
        try m.settleClaim(claim, received: 60, now: anchorDay(1), lang: "zh-Hans")
        // 阴性对照两行：一笔**还没回来**的垫付、一笔根本不是垫付的普通消费。
        _ = try putClaim(m, 45, merchant: "待回")
        _ = try putPlain(m, 12)

        let rows = try allRows(m)
        // 已归档段里那一桶印的是**原垫付额**（它就是那天垫出去的钱）。
        // ⚠️ `settled(_:)` 只收**正数垫付行**，所以这个数仍然是 100 ——
        //    ⛔ 别改成 `archive(...)`：那一支是给钻取页的，含回款行、`total` 是净额 40。
        let settled = ExpenseClaimLedger.buckets(ExpenseClaimLedger.settled(rows))
        #expect(settled.first?.total == 100)
        #expect(settled.first?.count == 1, "回款行被数进了「已回款 · N 笔」")
        // 归档那一桶：**只有**那两行（垫付 +100 与回款 −60），笔数只数垫付行、合计是净额。
        let archive = ExpenseClaimLedger.archive(rows)
        #expect(archive.first?.items.count == 2,
                "归档那一桶收错了行 —— 少了回款行，或把未结清垫付 / 普通消费也收了进来")
        #expect(archive.first?.count == 1)
        #expect(archive.first?.total == 40, "归档那一桶的净额只该是 100 − 60")
        // 而「还差多少」是算术的事：那 45 还在待办段里。
        #expect(ExpenseClaimLedger.outstanding(rows).count == 1)
        // v7：花掉的合计只认普通小票（那 12）；1.0 C 案下是 100 − 60 + 45 + 12 = 97。
        #expect(monthTotal(m) == 12)
    }

}

// MARK: - ⑦ 文案

struct ExpenseClaimCopyTests {

    /// 拒绝话术**点名做不到的是哪一件**，⛔ 不是一句「保存失败」——
    /// 四条互不相同，且中英都有。
    /// ⚠️ **2026-09-12 从五条收成四条**：`notApplicableToRefund`（负数垫付行）
    /// 并进了 `.markOnly` —— 那一行本来就归档得了，把它报成一次失败是假话，
    /// 而一条永不产生的拒绝会让这条测试一直替一句没人看得见的话占位。
    @Test("四条拒绝话术互不相同，中英都有")
    func refusalTextIsNamed() {
        for lang in ["zh-Hans", "en"] {
            let texts = ExpenseClaimLedger.Refusal.allCases.map {
                ExpenseClaimLedger.Refusal.text($0, lang: lang)
            }
            #expect(texts.count == 4)
            #expect(Set(texts).count == 4, "\(lang) 有两条拒绝说的是同一句话")
            #expect(texts.allSatisfy { !$0.isEmpty })
        }
        #expect(ExpenseClaimLedger.Refusal.text(.overpaid, lang: "zh-Hans")
                != ExpenseClaimLedger.Refusal.text(.overpaid, lang: "en"))
    }

    /// ⭐ 备注那句话**不许空**：它是账本里唯一解释回款行来历的东西。
    @Test("回款备注中英都不为空且不同")
    func repaymentNoteIsNeverEmpty() {
        #expect(!ExpenseClaimLedger.repaymentNote("zh-Hans").isEmpty)
        #expect(!ExpenseClaimLedger.repaymentNote("en").isEmpty)
        #expect(ExpenseClaimLedger.repaymentNote("zh-Hans")
                != ExpenseClaimLedger.repaymentNote("en"))
    }

    /// ⭐⭐ 回款确认卡那句话的**唯一一份**（手动路的 alert message 与 AI 那张单笔卡
    /// 逐字同一句）—— 这一条钉的是它**什么时候不许提「少回来的那一段」**。
    ///
    /// ⚠️ 抽出 `repayPreviewLine` 的那次修复（AI 那张卡无条件印「少回来的 £0.00」）
    /// 一条测试都没留下：把里面那道 `MoneyRounding.toMinorUnits(gap, …) > 0` 换成
    /// `gap > 0`（比 Double）或整条删掉，全批照旧全绿。下面三格就是它的会红读者。
    /// ⚠️ **全额那一支在手动路上结构性走不到**（`ExpenseClaimView.settle` 只在
    /// `gapMinor > 0` 时才举卡），所以「这一笔全额回来了」这句话唯一的上屏面是 AI 那张卡
    /// —— ⛔ 别因为「手动路看不见」就把这一支当死码删掉。
    @Test("回款预览句：全额那一趟⛔ 不许提「少回来的那一段」")
    func repayPreviewLineHidesTheGapWhenNothingIsLeft() {
        let day = Calendar.current.date(from: DateComponents(year: 2026, month: 9, day: 12))!
        func line(_ gap: Double, _ lang: String) -> String {
            ExpenseClaimLedger.repayPreviewLine(money: 100, gap: gap, day: day,
                                                merchant: "差旅垫付", currency: "GBP",
                                                lang: lang)
        }
        // ① gap 正好是 0：两种语言都⛔ 不许出现那半句。
        #expect(!line(0, "zh-Hans").contains("少回来"))
        #expect(!line(0, "en").contains("not returned"))
        // ② 真的少回来了 12：两种语言都**必须**说出来（⛔ 别把整条分支写死成全额）。
        #expect(line(12, "zh-Hans").contains("少回来"))
        #expect(line(12, "en").contains("not returned"))
        // ③ ⭐ 那道 `toMinorUnits` 的唯一会红读者：0.004 GBP 按最小单位判就是 0 ——
        //    换成 `gap > 0` 比 Double，这两格当场印出「少回来的 £0.00」。
        #expect(!line(0.004, "zh-Hans").contains("少回来"))
        #expect(!line(0.004, "en").contains("not returned"))
        // 中英不是同一句（漏了一侧时这一条会红）。
        #expect(line(0, "zh-Hans") != line(0, "en"))
    }

    /// 日期跟 **App 语言**走，⛔ 不跟系统语言走（这个 App 有自己的语言开关）。
    @Test("日期写法跟 App 语言走")
    func dayTextFollowsAppLanguage() {
        let day = Calendar.current.date(from: DateComponents(year: 2026, month: 8, day: 3))!
        let zh = ExpenseClaimLedger.dayText(day, "zh-Hans")
        let en = ExpenseClaimLedger.dayText(day, "en")
        #expect(!zh.isEmpty)
        #expect(!en.isEmpty)
        #expect(zh != en, "两种语言的日期写法一样 —— locale 没接上")
    }

}

// MARK: - ⑧ 报销那一行的三态（2026-08-31 B 档：修「回款清零 → 整页失联」）

/// ⭐ 这一组守的是**入口本身**，不是数字：`ExpenseClaimView` 全仓只有一处构造
/// （那一行的 `NavigationLink`），而那一行原来以「待回非空」为唯一闸门 ——
/// 最后一笔回款确认掉的那一刻，页内那个「已回款」历史出口连同整页一起失联，
/// 直到下一笔垫付出现。判据现在是静态纯函数（`ExpenseClaimOverviewRow.line`），
/// 这一组就是它唯一的读者。
///
/// ⚠️⚠️ **2026-09-01 P2 换了宿主，判据一个字没改**：那一行从账单页概览卡整件迁进
/// 钱包「往来」区。下面「全零 → 整行不渲染」说的是**判据回 nil**，⛔ 别把它读成
/// 「钱包里那一行会消失」—— 钱包是**目录性表面**（`SurfaceDegradation.catalog`），
/// 那一行恒在、只是右边不印数字。宿主那一半由 `SurfaceDegradationTests` 钉着。
struct ExpenseClaimOverviewLineTests {

    /// 两档的文案取自**既有的两把 key**（「待回款」= 概览行原样、「已回款」= 页内历史出口
    /// 那一行）—— 同一件事一个名字，⛔ 别为这一行另造第三个词。
    @Test("两档的名字与页内那一行逐字同源，且中英不同")
    func labelsReuseTheExistingKeys() {
        for lang in ["zh-Hans", "en"] {
            #expect(!L("待回款", "To claim back", lang).isEmpty)
            #expect(!L("已回款", "Claimed back", lang).isEmpty)
        }
        #expect(L("已回款", "Claimed back", "zh-Hans") != L("已回款", "Claimed back", "en"))
    }
}


// MARK: - ⑧b 「已回款 · N 笔」数的是垫付笔数（2026-09-12 C 案新增）

/// ⭐ 这一组是 `ExpenseClaimLedger.settled` / `archive` 两条**从库里数**的判据的会红读者，
/// 外加 `isRepayment` 那条符号判据的**命名读者**（它在生产代码里已经没有调用点，
/// 「垫过几次」今天由 `settled` / `archive` 里的 `amount > 0` 直接答 ——
/// ⛔ 别照上一版的碑以为屏上那个数是 `isRepayment` 挡出来的）。
///
/// C 案在同一个 `reimbursable` 档里造出了第二族行（回款 = 负数 + 已结清）。
/// 屏幕上那句「已回款 · N 笔」问的是**「垫过几次」**，所以：
/// · `settled(_:)` 只收**正数**垫付行 ⇒ 一笔全额回款之后那个数仍是 **1**；
/// · `archive(_:)` **收下**回款行 ⇒ 钻进去那一页看得见钱是怎么回来的；
/// · 而「有没有东西可看」由 `archive(_:)` 说了算、那个数由
///   `historyCount(claimCount:rowCount:)` 兜底 —— 2026-09-12 终验那一刀，
///   会红的读者是本组的 `archivedNegativeClaimRowStaysReachable`。
/// ⚠️ 上面 ⑧ 那一组喂的是裸整数（判据纯函数），这一组**从库里数**——
/// 少了它，谁哪天把 `settled` 写回「全部已结清的本档行」，⑧ 那一组一条都不会红。
@MainActor
struct ExpenseClaimSettledCountTests {

    /// 历史计数的纯函数形态：数得出垫付笔数就用它，数不出才退回行数。
    @Test("historyCount：数得出垫付笔数就用它，数不出退回行数")
    func historyCountFallsBackToRowCount() {
        #expect(ExpenseClaimLedger.historyCount(claimCount: 2, rowCount: 3) == 2)
        #expect(ExpenseClaimLedger.historyCount(claimCount: 0, rowCount: 1) == 1)
        #expect(ExpenseClaimLedger.historyCount(claimCount: 0, rowCount: 0) == 0)
    }

    /// 阴性对照：还没结清的那一族**一个都不是**回款行（符号不对 / 时刻不在）。
    @Test("未结清的垫付与负数垫付行都不算回款行")
    func isRepaymentNeedsAllThreeSlots() throws {
        let m = try makeManager()
        let due = try putClaim(m, 100)
        let negativeDue = try putClaim(m, -30, merchant: "差旅垫付退款")
        let plain = try putPlain(m, 40)

        #expect(ExpenseClaimLedger.isRepayment(due) == false, "正数、且没结清")
        #expect(ExpenseClaimLedger.isRepayment(negativeDue) == false, "负数但没结清")
        #expect(ExpenseClaimLedger.isRepayment(plain) == false, "根本不是垫付档")
        // 两笔未结清的垫付都还在待办段里（负数那一笔照旧进 —— 读侧口径没变）。
        #expect(ExpenseClaimLedger.outstanding(try allRows(m)).count == 2)
    }
}
