//
//  EntryRefTests.swift
//  financeTests
//
//  **单笔身份定位层（B4-01）的会红读者**（蓝图 §3 波4 表那一行）。
//
//  ⭐⭐ 本波的头号风险是 **🎯 误指一笔** —— ⛔ 不是「改太多」，是「改错那一个」。
//     所以这个文件里每一条测试都在问同一个问题：
//     **「答不出唯一一笔的时候，它拒了吗？」**
//
//  六组读者：
//  ① `EntryRefLatestTests` —— 「最新一笔」的边界（0 / 1 / n / 越界 / 并列同刻），
//     ⭐ 含那条把裁定钉死的对照：`.latest(1)` 指的是**记账时刻**最后那一笔，
//       ⛔ 不是账单页最上面那一行（交易日期最新的那一笔）。
//  ② `EntryRefReceiptTests` —— 「刚才那笔」的裁定：回执当判据、账本当校验，
//     两者不一致就拒；⛔ 拿不到回执时不许降级成 `.latest(1)`。
//  ③ `EntryRefFilterTests` —— **各筛选维 × 命中 0/1/N 三档**（本文件的主体）。
//  ④ `EntryRefGateSeparationTests` —— ⭐⭐ **两条闸的对拍**：
//     同一句话上 `needsNarrowerScope` 与本层给出**相反**的答案，
//     且各自的输入变量对另一条闸**结构上不可见**。
//  ⑤ `EntryRefOrderParityTests` —— 样本行的顺序与确认卡那一份对拍（⛔ 不许各排一套），
//     外加 `EntryCandidate(_ txn:)` 的逐格桥接（「印了而落不进库」那条老账的反面）。
//  ⑥ `EntryRefPreviewTests` —— 预览行真的印得出商户/金额/日期，条数走确认卡那份上限。
//
//  ⚠️ 零 `import FoundationModels`：这一层**没有模型**（判据全是纯函数）。
//  ⚠️ ⛔ 不碰 `UserDefaults.standard`；两条要库的测试用内存容器。
//

import Testing
import Foundation
import SwiftData
@testable import finance

// MARK: - 脚手架

private func local(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date {
    Calendar.current.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
}

/// 「现在」= 2026-09-20。⇒ 自然月档下「本期」= 9 月、「上期」= 8 月。
private let now = local(2026, 9, 20)

/// 记账时刻的基准：同一天上午，逐笔加一小时 ⇒ **序号越大记得越晚**。
private func stamp(_ i: Int) -> Date {
    local(2026, 9, 20, 9).addingTimeInterval(Double(i) * 3600)
}

private func row(_ i: Int,
                 _ merchant: String,
                 _ category: String,
                 _ currency: String,
                 _ amount: Double,
                 date: Date,
                 entryKind: String? = nil,
                 settledAt: Date? = nil,
                 accountName: String? = nil) -> EntryCandidate {
    EntryCandidate(id: UUID(), date: date, createdAt: stamp(i),
                   merchant: merchant, category: category, currency: currency,
                   amount: amount, entryKind: entryKind, settledAt: settledAt,
                   accountName: accountName)
}

/// 八行样本账本。⚠️ **第 8 行是这份夹具的心脏**：它的**记账时刻最晚**（stamp 8）
/// 而**交易日期最早**（8 月 20）—— 「最新一笔」的两种读法在它身上分岔，
/// 而本层的裁定（取记账时刻）就钉在这一行上。
@MainActor
private func fixture() -> [EntryCandidate] {
    [
        row(1, "Tesco", "日用", "GBP", 12.40, date: local(2026, 9, 3)),
        row(2, "Tesco Express", "日用", "GBP", 3.20, date: local(2026, 9, 4)),
        row(3, "Starbucks", "餐饮", "GBP", 4.50, date: local(2026, 9, 5)),
        row(4, "Costa", "餐饮", "CNY", 45, date: local(2026, 9, 6)),
        row(5, "健身卡充值", "储值", "GBP", 100, date: local(2026, 9, 7),
            entryKind: LedgerEntryKind.topUp.rawValue, accountName: "健身卡"),
        row(6, "老王", "往来", "GBP", 300, date: local(2026, 9, 8),
            entryKind: LedgerEntryKind.loanOut.rawValue),
        row(7, "Amazon", "购物", "EUR", 250, date: local(2026, 9, 9)),
        row(8, "差旅垫付", "交通", "GBP", 80, date: local(2026, 8, 20),
            entryKind: LedgerEntryKind.reimbursable.rawValue,
            settledAt: local(2026, 9, 1)),
    ]
}

/// 自然月档（⛔ 别跟随本机的发薪日设置 —— 那会让这份夹具在别人机器上换一套时段）。
private let naturalMonth = 1

private func resolve(_ ref: EntryRef, _ rows: [EntryCandidate]) -> EntryRefOutcome {
    EntryRefRules.resolve(ref, in: rows, now: now,
                          calendar: .current, startDay: naturalMonth)
}

private func refusal(_ outcome: EntryRefOutcome) -> EntryRefRefusal? {
    if case .refused(let rejection) = outcome { return rejection.refusal }
    return nil
}

private func rejection(_ outcome: EntryRefOutcome) -> EntryRefRejection? {
    if case .refused(let rejection) = outcome { return rejection }
    return nil
}

private func match(_ outcome: EntryRefOutcome) -> EntryRefMatch? {
    if case .resolved(let hit) = outcome { return hit }
    return nil
}

// MARK: - ① 「最新一笔」的边界

@MainActor
struct EntryRefLatestTests {

    @Test("⭐⭐ `.latest(1)` 取的是**记账时刻**最后那一笔，⛔ 不是账单页最上面那一行")
    func latestFollowsRecordTimeNotTransactionDate() {
        let rows = fixture()
        guard let hit = match(resolve(.latest(1), rows)) else {
            Issue.record("八行账本上「最新一笔」应当指得出唯一一笔")
            return
        }
        // 记账时刻最后的是第 8 行（差旅垫付），而它的交易日期是**八月**。
        #expect(hit.preview.merchant == "差旅垫付")
        #expect(hit.preview.date == local(2026, 8, 20))
        // 反面：交易日期最新的那一行（Amazon，9 月 9 日）**不是**答案 ——
        // 这一条就是裁定「顺序判据取 createdAt」的钉子，⛔ 别把它改绿。
        #expect(hit.preview.merchant != "Amazon")
    }

    @Test("`.latest(n)` = 倒数第 n 笔；n = 全部笔数时落在最早记的那一笔上")
    func latestWalksBackwards() {
        let rows = fixture()
        #expect(match(resolve(.latest(2), rows))?.preview.merchant == "Amazon")
        #expect(match(resolve(.latest(8), rows))?.preview.merchant == "Tesco")
    }

    @Test("账本不到 n 笔 ⇒ notEnoughEntries，且如实说账本一共几笔")
    func latestBeyondLedger() {
        let rows = fixture()
        guard let out = rejection(resolve(.latest(9), rows)) else {
            Issue.record("越界的「倒数第 9 笔」必须拒绝")
            return
        }
        #expect(out.refusal == .notEnoughEntries)
        #expect(out.ledgerCount == 8)
    }

    @Test("n < 1 ⇒ badIndex，⛔ 不许静默折成 1")
    func latestRejectsNonPositiveIndex() {
        let rows = fixture()
        #expect(refusal(resolve(.latest(0), rows)) == .badIndex)
        #expect(refusal(resolve(.latest(-3), rows)) == .badIndex)
    }

    @Test("空账本 ⇒ emptyLedger（⛔ 不是 noMatch —— 对一本空账说「换个说法」是废话）")
    func latestOnEmptyLedger() {
        let out = resolve(.latest(1), [])
        #expect(refusal(out) == .emptyLedger)
        #expect(rejection(out)?.ledgerCount == 0)
    }

    @Test("⭐ 记账时刻并列 ⇒ tooMany（「最后那一笔」本身就不唯一，⛔ 不许拿一个看不见的键排开）")
    func latestTieIsRefused() {
        let same = stamp(5)
        let a = EntryCandidate(id: UUID(), date: local(2026, 9, 3), createdAt: same,
                               merchant: "A", category: "日用", currency: "GBP", amount: 10)
        let b = EntryCandidate(id: UUID(), date: local(2026, 9, 4), createdAt: same,
                               merchant: "B", category: "日用", currency: "GBP", amount: 20)
        let older = EntryCandidate(id: UUID(), date: local(2026, 9, 1), createdAt: stamp(1),
                                   merchant: "C", category: "日用", currency: "GBP", amount: 30)
        guard let out = rejection(resolve(.latest(1), [a, b, older])) else {
            Issue.record("两笔同刻时「最新一笔」必须拒绝")
            return
        }
        #expect(out.refusal == .tooMany)
        #expect(out.matchedCount == 2)
        #expect(out.samples.count == 2)
    }

    @Test("并列出现在第 n 名上一样拒（判据是「与第 n 名同刻的行有几行」）")
    func latestTieAtNthPosition() {
        let newest = EntryCandidate(id: UUID(), date: local(2026, 9, 9), createdAt: stamp(9),
                                    merchant: "Newest", category: "日用",
                                    currency: "GBP", amount: 1)
        let same = stamp(4)
        let a = EntryCandidate(id: UUID(), date: local(2026, 9, 3), createdAt: same,
                               merchant: "A", category: "日用", currency: "GBP", amount: 10)
        let b = EntryCandidate(id: UUID(), date: local(2026, 9, 4), createdAt: same,
                               merchant: "B", category: "日用", currency: "GBP", amount: 20)
        let rows = [newest, a, b]
        #expect(match(resolve(.latest(1), rows))?.preview.merchant == "Newest")
        #expect(refusal(resolve(.latest(2), rows)) == .tooMany)
    }
}

// MARK: - ② 「刚才那笔」

@MainActor
struct EntryRefReceiptTests {

    @Test("回执那一笔仍是账本里最后写进去的那一笔 ⇒ 指得出来")
    func receiptStillNewest() {
        let rows = fixture()
        let newest = rows.max { $0.createdAt < $1.createdAt }!
        let hit = match(resolve(.justLogged(newest.id), rows))
        #expect(hit?.id == newest.id)
        #expect(hit?.preview.merchant == "差旅垫付")
    }

    @Test("⭐⭐ 回执之后又有别的写入 ⇒ staleReceipt，并把**两笔都印出来**让用户挑")
    func receiptGoneStaleAfterAnotherWrite() {
        let rows = fixture()
        let receipt = rows[2]                       // Starbucks（第 3 笔记的）
        guard let out = rejection(resolve(.justLogged(receipt.id), rows)) else {
            Issue.record("回执不再是最后一笔时必须拒绝")
            return
        }
        #expect(out.refusal == .staleReceipt)
        #expect(out.matchedCount == 2)
        // 契约：samples[0] = 回执那一笔、samples[1] = 最后写进去的那一笔。
        #expect(out.samples.count == 2)
        #expect(out.samples.first?.merchant == "Starbucks")
        #expect(out.samples.last?.merchant == "差旅垫付")
    }

    @Test("⛔ 拿不到回执时落 noReceipt —— **不许**降级成「账本里最新的那一笔」")
    func noReceiptNeverFallsBackToLatest() {
        let rows = fixture()
        let out = resolve(.justLogged(nil), rows)
        #expect(refusal(out) == .noReceipt)
        // 反面对照：同一本账上 `.latest(1)` 是指得出来的 —— 两条路**结论相反**，
        // 这正是「⛔ 不许静默降级」的可测形态。
        #expect(match(resolve(.latest(1), rows)) != nil)
    }

    @Test("回执指的那一笔已经不在账本里 ⇒ receiptGone")
    func receiptRowDeleted() {
        let rows = fixture()
        #expect(refusal(resolve(.justLogged(UUID()), rows)) == .receiptGone)
    }

    @Test("空账本上「刚才那笔」落 emptyLedger（⛔ 不是 receiptGone）")
    func receiptOnEmptyLedger() {
        #expect(refusal(resolve(.justLogged(UUID()), [])) == .emptyLedger)
    }

    @Test("最后写进去的那一笔本身并列同刻 ⇒ tooMany（连校验都立不住）")
    func receiptWithTiedNewest() {
        let same = stamp(7)
        let a = EntryCandidate(id: UUID(), date: local(2026, 9, 3), createdAt: same,
                               merchant: "A", category: "日用", currency: "GBP", amount: 10)
        let b = EntryCandidate(id: UUID(), date: local(2026, 9, 4), createdAt: same,
                               merchant: "B", category: "日用", currency: "GBP", amount: 20)
        #expect(refusal(resolve(.justLogged(a.id), [a, b])) == .tooMany)
    }
}

// MARK: - ③ 各筛选维 × 命中 0 / 1 / N

@MainActor
struct EntryRefFilterTests {

    // MARK: 商户

    @Test("商户：子串圈到两家店 ⇒ tooMany（⛔ 绝不静默挑一个）")
    func merchantSubstringHitsTwo() {
        let out = rejection(resolve(.byFilter(EntryScope(merchant: "Tesco")), fixture()))
        #expect(out?.refusal == .tooMany)
        #expect(out?.matchedCount == 2)
    }

    @Test("商户：唯一命中 ⇒ 指得出来")
    func merchantHitsOne() {
        let hit = match(resolve(.byFilter(EntryScope(merchant: "Starbucks")), fixture()))
        #expect(hit?.preview.merchant == "Starbucks")
    }

    @Test("商户：一笔都没对上 ⇒ noMatch（⛔ 不是 tooMany、也⛔ 不是 needsNarrowerScope 那句话）")
    func merchantHitsNone() {
        #expect(refusal(resolve(.byFilter(EntryScope(merchant: "Nando")), fixture())) == .noMatch)
    }

    // MARK: 分类

    @Test("分类：两笔餐饮 ⇒ tooMany；一笔购物 ⇒ 指得出来")
    func categoryDimension() {
        #expect(refusal(resolve(.byFilter(EntryScope(category: "餐饮")), fixture())) == .tooMany)
        #expect(match(resolve(.byFilter(EntryScope(category: "购物")), fixture()))?
            .preview.merchant == "Amazon")
        #expect(refusal(resolve(.byFilter(EntryScope(category: "婚礼")), fixture())) == .noMatch)
    }

    // MARK: 币种（⭐ `LedgerEditRequest` 没有这一维 —— 门 A 进不了那条路的第一条理由）

    @Test("币种：EUR 唯一命中；GBP 六笔 ⇒ tooMany")
    func currencyDimension() {
        #expect(match(resolve(.byFilter(EntryScope(currency: "EUR")), fixture()))?
            .preview.merchant == "Amazon")
        let many = rejection(resolve(.byFilter(EntryScope(currency: "GBP")), fixture()))
        #expect(many?.refusal == .tooMany)
        #expect(many?.matchedCount == 6)
    }

    @Test("币种：小写/带空格照样命中（归一化逐字照 LedgerRowMatcher 那一份）")
    func currencyIsNormalised() {
        #expect(match(resolve(.byFilter(EntryScope(currency: " eur ")), fixture()))?
            .preview.merchant == "Amazon")
    }

    // MARK: 资金流动档

    @Test("档位：充值 / 借贷 / 垫付各唯一命中；普通消费五笔 ⇒ tooMany")
    func kindDimension() {
        #expect(match(resolve(.byFilter(EntryScope(kind: .topUp)), fixture()))?
            .preview.merchant == "健身卡充值")
        #expect(match(resolve(.byFilter(EntryScope(kind: .loan)), fixture()))?
            .preview.merchant == "老王")
        #expect(match(resolve(.byFilter(EntryScope(kind: .reimbursable)), fixture()))?
            .preview.merchant == "差旅垫付")
        let plain = rejection(resolve(.byFilter(EntryScope(kind: .plain)), fixture()))
        #expect(plain?.refusal == .tooMany)
        #expect(plain?.matchedCount == 5)
        #expect(refusal(resolve(.byFilter(EntryScope(kind: .savingsDeposit)), fixture())) == .noMatch)
    }

    // MARK: 结清状态（⭐ 也是 `LedgerEditRequest` 没有的一维；B4-05 要靠它）

    @Test("结清：已结清唯一命中；未结清七笔 ⇒ tooMany")
    func settleStateDimension() {
        #expect(match(resolve(.byFilter(EntryScope(settleState: .settled)), fixture()))?
            .preview.merchant == "差旅垫付")
        let outstanding = rejection(resolve(.byFilter(EntryScope(settleState: .outstanding)),
                                            fixture()))
        #expect(outstanding?.refusal == .tooMany)
        #expect(outstanding?.matchedCount == 7)
    }

    // MARK: 储值账户

    @Test("账户：折叠键相等 ⇒ 唯一命中；⛔ 不是子串（「健身年卡」对不上「健身卡」）")
    func accountDimension() {
        #expect(match(resolve(.byFilter(EntryScope(account: "健身卡")), fixture()))?
            .preview.merchant == "健身卡充值")
        #expect(refusal(resolve(.byFilter(EntryScope(account: "健身年卡")), fixture())) == .noMatch)
    }

    @Test("「一张卡都没归」七笔 ⇒ tooMany")
    func accountIsEmptyDimension() {
        let out = rejection(resolve(.byFilter(EntryScope(accountIsEmpty: true)), fixture()))
        #expect(out?.refusal == .tooMany)
        #expect(out?.matchedCount == 7)
    }

    // MARK: 金额两维

    @Test("金额：超过 200 的两笔 ⇒ tooMany；再加一维币种就落到唯一一笔")
    func amountDimension() {
        let above = EntryScope(amountAbove: LedgerAmountBound(200, inclusive: false))
        let out = rejection(resolve(.byFilter(above), fixture()))
        #expect(out?.refusal == .tooMany)
        #expect(out?.matchedCount == 2)

        let narrowed = EntryScope(currency: "EUR",
                                  amountAbove: LedgerAmountBound(200, inclusive: false))
        #expect(match(resolve(.byFilter(narrowed), fixture()))?.preview.merchant == "Amazon")
    }

    @Test("金额：上下界一起收窄到唯一一笔（口径 abs，与查/改同一份）")
    func amountBothBounds() {
        let scope = EntryScope(amountAbove: LedgerAmountBound(100, inclusive: false),
                               amountBelow: LedgerAmountBound(260, inclusive: true))
        #expect(match(resolve(.byFilter(scope), fixture()))?.preview.merchant == "Amazon")
    }

    // MARK: 时段

    @Test("时段：上期（8 月）唯一命中；本期七笔 ⇒ tooMany")
    func periodDimension() {
        #expect(match(resolve(.byFilter(EntryScope(period: .lastPeriod)), fixture()))?
            .preview.merchant == "差旅垫付")
        let thisPeriod = rejection(resolve(.byFilter(EntryScope(period: .thisPeriod)), fixture()))
        #expect(thisPeriod?.refusal == .tooMany)
        #expect(thisPeriod?.matchedCount == 7)
    }

    @Test("时段 × 商户：条件都在、就是没有这样一笔 ⇒ noMatch")
    func periodAndMerchantHitsNone() {
        let scope = EntryScope(period: .lastPeriod, merchant: "Starbucks")
        #expect(refusal(resolve(.byFilter(scope), fixture())) == .noMatch)
    }

    // MARK: 零维 / 空账本

    @Test("⭐ 零筛选维在这一层**不是**拒绝理由：整本账八笔 ⇒ tooMany（数出来的，不是判出来的）")
    func emptyScopeCountsInsteadOfRefusingUpFront() {
        let out = rejection(resolve(.byFilter(EntryScope()), fixture()))
        #expect(out?.refusal == .tooMany)
        #expect(out?.matchedCount == 8)
    }

    @Test("空账本上任何筛选维都落 emptyLedger")
    func filterOnEmptyLedger() {
        #expect(refusal(resolve(.byFilter(EntryScope(merchant: "Tesco")), [])) == .emptyLedger)
    }
}

// MARK: - ④ ⭐⭐ 两条闸的对拍（本文件最重要的一组）

@MainActor
struct EntryRefGateSeparationTests {

    /// 一笔 Tesco 的账本。
    private func oneTesco() -> [EntryCandidate] {
        [row(1, "Tesco", "日用", "GBP", 12.40, date: local(2026, 9, 3))]
    }

    /// 两笔 Tesco 的账本（只多一行，筛选维一个字没变）。
    private func twoTescos() -> [EntryCandidate] {
        [row(1, "Tesco", "日用", "GBP", 12.40, date: local(2026, 9, 3)),
         row(2, "Tesco Express", "日用", "GBP", 3.20, date: local(2026, 9, 4))]
    }

    @Test("⭐⭐ 同一句话、相反的答案 ①：零筛选维 + 账本只有一笔 ⇒ 那条闸拒、这条闸放行")
    func zeroScopeOnASingleRowLedger() {
        // 「改」动词那一层：一维筛选都没有 ⇒ needsNarrowerScope（它挡的是「改太多」）。
        let request = LedgerEditRequest(action: .delete, period: .allTime)
        #expect(LedgerEditRules.unsupported(request) == .needsNarrowerScope)
        // 定位层：账本里只有一笔账，「那笔」命中恰好 1 ⇒ **放行**（它挡的是「改错那一个」）。
        #expect(match(resolve(.byFilter(EntryScope()), oneTesco())) != nil)
    }

    @Test("⭐⭐ 同一句话、相反的答案 ②：商户 Tesco 圈到 12 笔 ⇒ 那条闸放行、这条闸拒")
    func namedMerchantWithManyRows() {
        let request = LedgerEditRequest(action: .delete, period: .allTime, merchant: "Tesco")
        // 批量改 / 删 12 笔 Tesco 是**正当请求** —— 那一层放行，也应该放行。
        #expect(LedgerEditRules.unsupported(request) == nil)
        // 而「Tesco 那笔」指不出唯一一笔 ⇒ 这一层拒。
        #expect(refusal(resolve(.byFilter(EntryScope(merchant: "Tesco")), twoTescos())) == .tooMany)
    }

    @Test("⭐ 判据不共用 ①：**加一个筛选维**翻转那条闸，而这一层的结论一个字不变")
    func addingADimensionFlipsOnlyTheOtherGate() {
        let rows = oneTesco()
        let bare = LedgerEditRequest(action: .delete, period: .allTime)
        let named = LedgerEditRequest(action: .delete, period: .allTime, merchant: "Tesco")
        #expect(LedgerEditRules.unsupported(bare) == .needsNarrowerScope)
        #expect(LedgerEditRules.unsupported(named) == nil)
        // 这一层：两种说法命中的都是同一笔（账本里就那一笔）⇒ 结论不变。
        #expect(match(resolve(.byFilter(EntryScope()), rows))?.id == rows[0].id)
        #expect(match(resolve(.byFilter(EntryScope(merchant: "Tesco")), rows))?.id == rows[0].id)
    }

    @Test("⭐ 判据不共用 ②：**账本多一行**翻转这一层，而那条闸的输入里根本没有账本")
    func addingARowFlipsOnlyThisGate() {
        let scope = EntryScope(merchant: "Tesco")
        // 同一个请求参数，跑两本不同的账。
        let request = LedgerEditRequest(action: .delete, period: .allTime, merchant: "Tesco")
        #expect(LedgerEditRules.unsupported(request) == nil)      // 与账本无关，恒定
        #expect(match(resolve(.byFilter(scope), oneTesco())) != nil)
        #expect(refusal(resolve(.byFilter(scope), twoTescos())) == .tooMany)
    }

    @Test("⭐ 拒绝档一个都不共用：两张拒绝表的 rawValue 集合不相交")
    func refusalVocabulariesAreDisjoint() {
        let mine = Set(EntryRefRefusal.allCases.map(\.rawValue))
        let theirs = Set(LedgerEditRefusal.allCases.map(\.rawValue))
        #expect(mine.isDisjoint(with: theirs))
        // 顺带钉住：这一层**没有**一条叫 needsNarrowerScope 的档 ——
        // 有了它就说明有人把「改太多」那条判据抄了过来。
        #expect(!mine.contains(LedgerEditRefusal.needsNarrowerScope.rawValue))
    }

    @Test("⭐ 时段默认值刻意相反：那一层默认本期（保护），这一层默认全部时间（不替用户加条件）")
    func defaultPeriodsAreDeliberatelyOpposite() {
        #expect(LedgerEditRequest().period == .thisPeriod)
        #expect(EntryScope().period == .allTime)
        // 反面对照：若这一层默认成本期，8 月那一笔就会被一个用户没说出口的条件挡在外面 ——
        // 而那会把「命中 8 笔 ⇒ 拒」偷偷变成「命中 7 笔 ⇒ 还是拒」…直到它变成 1 笔为止。
        let all = rejection(resolve(.byFilter(EntryScope()), fixture()))
        let thisPeriod = rejection(resolve(.byFilter(EntryScope(period: .thisPeriod)), fixture()))
        #expect(all?.matchedCount == 8)
        #expect(thisPeriod?.matchedCount == 7)
    }
}

// MARK: - ⑤ 顺序对拍 + 逐格桥接

@MainActor
private func makeManager() throws -> TransactionManager {
    let schema = Schema(versionedSchema: StreetSchemaV1.self)
    let container = try ModelContainer(
        for: schema,
        configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    return TransactionManager(context: ModelContext(container))
}

@MainActor
struct EntryRefOrderParityTests {

    @Test("⭐ 样本行与确认卡逐位同序，包括日期和记账时刻都并列", arguments: [false, true])
    func previewOrderMatchesBulkCardSamples(tied: Bool) throws {
        let m = try makeManager()
        // 两笔同一天（⇒ 逼出「同日再按记账时刻」那一半判据），另两笔各一天。
        let alpha = try m.save(amount: 10, currency: "GBP", merchant: "Alpha",
                       date: local(2026, 9, 5), category: "日用", allowDuplicate: true,
                       presetID: UUID(uuidString: "00000000-0000-0000-0000-000000000001")).transaction
        let bravo = try m.save(amount: 20, currency: "GBP", merchant: "Bravo",
                       date: local(2026, 9, 5), category: "日用", allowDuplicate: true,
                       presetID: UUID(uuidString: "00000000-0000-0000-0000-000000000002")).transaction
        alpha.createdAt = now
        bravo.createdAt = tied ? now : now.addingTimeInterval(1)
        try m.context.save()
        _ = try m.save(amount: 30, currency: "GBP", merchant: "Charlie",
                       date: local(2026, 9, 7), category: "日用", allowDuplicate: true)
        _ = try m.save(amount: 40, currency: "GBP", merchant: "Delta",
                       date: local(2026, 9, 3), category: "日用", allowDuplicate: true)

        let request = LedgerEditRequest(action: .delete, period: .allTime)
        guard let plan = m.bulkEditPlan(request, now: now, startDay: naturalMonth) else {
            Issue.record("零筛选维的删除请求应当算得出 plan（闸门在别处，不在这里）")
            return
        }
        let rows = m.rangeTransactions(from: .distantPast, to: .distantFuture)
            .map { EntryCandidate($0) }
        let mine = EntryRefRules.previewOrder(rows)
            .prefix(BulkEditLimits.sampleCount)
            .map(\.merchant)
        #expect(plan.samples.map(\.merchant) == Array(mine))
        #expect(Array(mine) == ["Charlie", tied ? "Alpha" : "Bravo", tied ? "Bravo" : "Alpha"])
        let reverse = EntryRefRules.previewOrder(Array(rows.reversed()))
            .prefix(BulkEditLimits.sampleCount).map(\.merchant)
        #expect(Array(mine) == Array(reverse))
    }

    @Test("⭐ `EntryCandidate(_:)` 逐格照抄库里那一行（⛔ 不在桥上做任何折算）")
    func candidateBridgeCopiesEveryCell() throws {
        let m = try makeManager()
        let settled = local(2026, 9, 10)
        let saved = try m.save(amount: -12.5, currency: "EUR", merchant: "Refund Shop",
                               date: local(2026, 9, 4), category: "购物",
                               allowDuplicate: true,
                               entryKind: LedgerEntryKind.reimbursable.rawValue,
                               settledAt: settled,
                               accountName: "健身卡").transaction
        let snapshot = EntryCandidate(saved)
        #expect(snapshot.id == saved.id)
        #expect(snapshot.date == saved.date)
        #expect(snapshot.createdAt == saved.createdAt)
        #expect(snapshot.merchant == "Refund Shop")
        #expect(snapshot.category == saved.category)
        #expect(snapshot.currency == "EUR")
        #expect(snapshot.amount == -12.5)
        #expect(snapshot.entryKind == LedgerEntryKind.reimbursable.rawValue)
        #expect(snapshot.settledAt == settled)
        #expect(snapshot.accountName == "健身卡")
    }

    @Test("选中判据与印法是两条：记账序的头一笔 ≠ 印法的头一笔（本夹具上就不同）")
    func recordOrderAndPreviewOrderAreDifferentThings() {
        let rows = fixture()
        #expect(EntryRefRules.recordOrder(rows).first?.merchant == "差旅垫付")
        #expect(EntryRefRules.previewOrder(rows).first?.merchant == "Amazon")
    }
}

// MARK: - ⑥ 预览

@MainActor
struct EntryRefPreviewTests {

    @Test("指到那一笔时，卡上印得出商户 / 金额 / 日期，且那一行指得回原来那一笔")
    func matchCarriesAReadablePreview() {
        let rows = fixture()
        guard let hit = match(resolve(.byFilter(EntryScope(merchant: "Amazon")), rows)) else {
            Issue.record("Amazon 只有一笔，应当指得出来")
            return
        }
        #expect(hit.preview.merchant == "Amazon")
        #expect(hit.preview.amount == 250)
        #expect(hit.preview.currency == "EUR")
        #expect(hit.preview.date == local(2026, 9, 9))
        #expect(hit.preview.category == "购物")
        // ⭐ 预览行的 id 就是那一笔的 id —— 印出来的那一行必须指得回它说的那一笔。
        #expect(hit.preview.id == hit.id)
    }

    @Test("拒绝时印的样本条数走确认卡那份上限，而 matchedCount 说的是**真实**命中数")
    func rejectionSamplesAreCappedButTheCountIsHonest() {
        guard let out = rejection(resolve(.byFilter(EntryScope(kind: .plain)), fixture())) else {
            Issue.record("五笔普通消费必须落进拒绝")
            return
        }
        #expect(out.matchedCount == 5)
        #expect(out.samples.count == BulkEditLimits.sampleCount)
        // 样本按印法排（最近的几笔在前）。
        #expect(out.samples.first?.merchant == "Amazon")
    }

    @Test("命中 0 / 越界那几档不印样本（没有可印的东西，⛔ 不许编一行出来）")
    func emptyRefusalsCarryNoSamples() {
        #expect(rejection(resolve(.byFilter(EntryScope(merchant: "Nando")), fixture()))?
            .samples.isEmpty == true)
        #expect(rejection(resolve(.latest(99), fixture()))?.samples.isEmpty == true)
        #expect(rejection(resolve(.latest(1), []))?.samples.isEmpty == true)
    }
}
