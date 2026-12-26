//
//  SpendingBasisTests.swift
//  financeTests
//
//  钉住 D-F 横切「不计入合计的行」（2026-08-18 轮 R-L）。
//
//  ## ⚠️⚠️ 用户**分两批**改判：这本夹具的每一个手算都重推过两次（⛔ 别照旧数核）
//
//  ### 第一批 · 2026-09-09（`loanOut` / `loanRepay` 翻成计入）
//
//  往来那两档从那天起 `countsTowardSpending == true`
//  （收付实现制：钱出了手就是支出、回来抵回去；用户原话与整段裁定在
//  `LedgerEntryKind` 文件头）。⇒ 排除档从 **5 档收成 3 档**（`topUp` / `savingsDeposit` /
//  `reimbursable`），那一批里变的数：
//  · `expectedNet` 52 → **192**（多了 +200 借出与 −60 回款）；
//  · `excludedSum` 350 → **210**；
//  · 「其他」分类桶 7 → **147**；计数卡「其他」那一行 1 次 / £7 → **2 次 / £147**；
//  · 日分段头 offset 2 从**空**变成 **£200**（「整天都不计入 ⇒ 段头为空」那条读者
//    改用一天纯口袋族的行来造，⛔ 没有被删）；
//  · 商户榜多了「张三」；「本月最大一笔」从 Pret £30 变成**张三 £200**；
//  · 那笔借出**会**触发保存洞察（改判前那条断言期望的是 nil），阴性对照换成充值；
//  · 人情往来那条「⛔ 不接判据」的判别器从「张三」换成「星巴克卡」
//    （张三那两笔改判后本来就计入，他在这条断言上已经分不出两种实现）。
//
//  ### 第二批 · 2026-09-12（`reimbursable` 也翻成计入 —— 用户答「B 同口径」）
//
//  排除档再从 **3 档收成 2 档**（只剩口袋族 `topUp` / `savingsDeposit`；
//  同批 `ExpenseClaimLedger` 的「已回款」换成 C 案 = 记一行回款，那一半由
//  `ExpenseClaimTests` 钉）。⇒ 这一批里**哪个数从几变几**：
//  · `expectedNet` 192 → **262**（多了 +70 等报销的垫付）；
//  · `excludedSum` 210 → **140**（只剩 100 充值 + 40 存入）；
//  · 「其他」分类桶 147 → **217**（多了那 +70）；
//  · 计数卡「其他」那一行 **2 次 / £147 → 3 次 / £217**（+70 是正支出 ⇒ 计次）；
//  · 商户榜多了「差旅垫付」（原来那句是 `!merchants.contains("差旅垫付")`）；
//  · 「本月最大一笔」**不变**（张三 £200 > 垫付 £70）；日分段头三条**全部不变**
//    （offset 2 那天没有垫付行；`pocketOnly` 那条本来就只喂充值/存入两行）；
//  · 导出往返那条的末句 `back.countsTowardSpending == false` → **true**
//    （那一行是 `reimbursable`，今天计入）；
//  · 逐档 inventory：false 3 → **2**、true 2 → **3**，`reimbursable` 那句从「维持不计入」
//    翻成「计入」。
//  ⭐ 每一条断言旁的理由句都跟着改成了实话 —— ⛔ 别只改数字留旧理由。
//
//  ### v7 · 2026-11-09（T 测试对账）：两批改判**在 v7 作废**
//
//  「花掉」口径采 v7（总纲 §7b、DATA-NOTES ⑥-1）：**只有普通小票（entryKind == nil）算支出**，
//  `LedgerEntryKind` 六档（C1 加了 `income`）全部 `countsTowardSpending == false`（不认识的档位照旧计入）。
//  ⇒ 数字回到第一批之前那一套：`expectedNet` 262 → **52**、`excludedSum` 140 → **350**；「其他」分类桶 → **7**；
//  商户榜上没有「张三」「差旅垫付」；「本月最大一笔」= **Pret £30**；那笔借出⛔ 不触发保存洞察（与充值同一边）；
//  导出往返那条的末句回到 `== false`。
//
//  ## 这一族测试的形状：**inventory**，不是「挑几个口径试试」
//
//  它照 `CategorySchemaInventoryTests.schemaStringColumnsAreAccountedFor` 的范式写
//  （那条在 V4 与 V5 各真红过一次）：**把全 App 的聚合口径逐个列出来、各自写明
//  「计还是不计」**，然后播一本含**全部档位**的账，逐个口径实跑对拍。
//  ⭐ 判据刻意不是「随便挑几个金额口径都排除了」—— 那种判据挡不住
//  「新写的第 16 个聚合忘了接判据」，而那正是这一轮最贵的那次投资会烂掉的方式。
//
//  三道读者各管一段（⛔ 别把它们合并，它们红的时机不同）：
//  ① 编译期 —— `LedgerEntryKind.countsTowardSpending` 的穷举 `switch`：
//     加一个档位不回答「算不算」当场编不过；
//     `ReviewRow.entryKind` / `categoryNetTotals` 的元组 / `dayTotals(shown:)` 的
//     第四格全部**没有默认值**：忘了传的新调用点当场编不过。
//  ② 本文件 —— 已有口径的语义漂移（有人把 filter 删了 / 把裁定改了）。
//  ③ `scripts/check-spending-basis.py` —— **新写的聚合函数不接判据**（源码机检，
//     照 `check-money-locale.py` 断言③ 那套「就地登记」）。
//
//  ⚠️ 零 `import FoundationModels`；⚠️ UserDefaults 一律注入。
//

import Testing
import Foundation
import SwiftData
@testable import finance

// MARK: - 脚手架

private func makeDefaults(_ label: String = #function) -> UserDefaults {
    let suite = "SpendingBasisTests.\(label).\(UUID().uuidString)"
    UserDefaults.standard.removePersistentDomain(forName: suite)
    return UserDefaults(suiteName: suite)!
}

@MainActor
private func makeManager(_ defaults: UserDefaults = makeDefaults()) throws -> TransactionManager {
    let schema = Schema(versionedSchema: StreetSchemaV1.self)
    let container = try ModelContainer(
        for: schema,
        configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    return TransactionManager(context: ModelContext(container), defaults: defaults)
}

/// 固定的「当月某一天」—— 全部断言都锚在同一个自然月里，⛔ 别用 `Date()`
/// （跨月那一秒跑测试会得到一本分在两个月里的账）。
private func anchorDay(_ offset: Int = 0) -> Date {
    let calendar = Calendar.current
    let monthStart = TransactionManager.monthRange(of: Date()).start
    return calendar.date(byAdding: .day, value: offset, to: monthStart)!
}

/// ⭐ **全档位账本**：普通消费 / 退款 / **五个档位各一笔** / 一个「不认识的档位」。
///
/// ⚠️ 夹具**一行都没动**（两次改判都只翻判据，⛔ 不改数据）—— 变的是它们分在哪一边：
/// · **计入的**：`+30`（餐饮 Pret）、`+20`（日用 Tesco）、`-5`（退款 Tesco）、
///   `+200`（借出 张三）、`-60`（回款 张三）、`+70`（等报销的垫付 差旅垫付）、
///   `+7`（不认识的档位，来自「更新版本的备份」）
///   → **净 262**（30 + 20 − 5 + 200 − 60 + 70 + 7）；
/// · **不计入的**：`+100` 充值、`+40` 存入 → 合计 **140**。
/// ⚠️ 借出/回款那两笔 2026-09-09 之前、垫付那一笔 2026-09-12 之前都在下面那一组里
///    （5 档全排除时净额是 52 / 排除和 350；只排除 3 档时是 192 / 210）。
/// ⚠️ 全部同币种（GBP）：跨币种是另一族测试的事，混进来只会让每个断言多一层。
@MainActor
private func seedAllKinds(_ m: TransactionManager) throws {
    func put(_ amount: Double, _ merchant: String, _ category: String,
             _ kind: String?, _ offset: Int) throws {
        _ = try m.save(amount: amount, currency: "GBP", merchant: merchant,
                       date: anchorDay(offset), category: category,
                       allowDuplicate: true, entryKind: kind)
    }
    try put(30, "Pret", "餐饮", nil, 0)
    try put(20, "Tesco", "日用", nil, 1)
    try put(-5, "Tesco", "日用", nil, 1)
    try put(100, "星巴克卡", "其他", LedgerEntryKind.topUp.rawValue, 2)
    try put(200, "张三", "其他", LedgerEntryKind.loanOut.rawValue, 2)
    try put(-60, "张三", "其他", LedgerEntryKind.loanRepay.rawValue, 3)
    try put(40, "存钱罐", "其他", LedgerEntryKind.savingsDeposit.rawValue, 3)
    try put(70, "差旅垫付", "其他", LedgerEntryKind.reimbursable.rawValue, 4)
    try put(7, "未来版本", "其他", "someFutureKind", 4)
}

/// 计入合计的净额（GBP）。v7 手算：30 + 20 − 5 + 7 = **52**（只有普通小票与不认识的档位）。
/// （1.0：2026-09-09 改判前是 52、09-12 改判前是 192、之后是 262 —— v7 把两批改判作废，回到 52。）
private let expectedNet: Double = 52
/// 不计入的那五笔加起来（GBP）：充值 100 + 借出 200 − 回款 60 + 存入 40 + 垫付 70 —— 任何一个口径漏接判据，差额就是它的某个子集。
private let excludedSum: Double = 100 + 200 - 60 + 40 + 70

// MARK: - ① 判据本体

@MainActor
struct SpendingBasisJudgementTests {

    /// ⭐⭐ **逐档 inventory**（两批改判之后的形状，⛔ 别改回「全档一个答案」）。
    ///
    /// 最早这条测试写的是「五个档位**全部**不计入」—— 一个 `for` 循环 + 一句数量断言。
    /// 那种写法今天不但假，而且**结构上挡不住这两次改判要挡的事故**：它只会在「有人加了
    /// 新档位」时红，不会在「有人把某一档的答案偷偷翻过去」时红。
    /// ⇒ 现在**一档一句**，两边都写死：两档 `false`、三档 `true`。
    /// 加一档 ⇒ 下面那句 `allCases.count` 先红；翻一档 ⇒ 它自己那一句红，
    /// 而失败信息里就写着这一档为什么该是这个答案。
    /// ⭐ v7（T，2026-11-09）：「花掉」口径采 v7 —— **只有普通小票（entryKind == nil）算支出**，六档全部不计入
    /// （总纲 §7b、DATA-NOTES ⑥-1、`LedgerEntryKind.countsTowardSpending` 的 v7 注释）。1.0 的 2026-09-09 / 09-12 两批改判
    /// （往来三档翻成计入）在 v7 作废；C1 另加了第六档 `income`（进账，不是花掉）。形状照旧「一档一句、两侧都数」。
    @Test("逐档钉死（v7）：六档全部不计入，只有普通小票算花掉")
    func eachKindAnswersTheSpendingQuestion() {
        // 口袋族 —— 「这笔钱还在你自己手里」。
        #expect(LedgerEntryKind.topUp.countsTowardSpending == false,
                "充值：钱从银行卡挪进卡里，一分没花")
        #expect(LedgerEntryKind.savingsDeposit.countsTowardSpending == false,
                "存入：钱换了个格子，没离开你")
        // 钱庄族 —— v7 里欠条 / 回款 / 报销都在钱庄，不算花掉、不进电力。
        #expect(LedgerEntryKind.loanOut.countsTowardSpending == false,
                "借出 / AA 垫付：v7 在钱庄，不算花掉（1.0 2026-09-09 改判成计入，v7 作废）")
        #expect(LedgerEntryKind.loanRepay.countsTowardSpending == false,
                "回款：v7 在钱庄，不算花掉")
        #expect(LedgerEntryKind.reimbursable.countsTowardSpending == false,
                "等报销的垫付：v7 挪进钱庄，不算花掉（1.0 2026-09-12 改判成计入，v7 作废）")
        #expect(LedgerEntryKind.income.countsTowardSpending == false,
                "进账：钱进来，不是花掉")

        // ⚠️ 这句挡的是「加了第七档却没人回答它算不算」：数一变就红。
        #expect(LedgerEntryKind.allCases.count == 6,
                "档位数变了：回 `LedgerEntryKind` 回答新那一档算不算，再来改这个数")
        #expect(LedgerEntryKind.allCases.filter { !$0.countsTowardSpending }.count == 6,
                "v7：六档都不计入 —— 有一档被翻成了计入")
        #expect(LedgerEntryKind.allCases.filter(\.countsTowardSpending).isEmpty,
                "v7：只有普通小票（nil）算花掉")
    }

    @Test("nil = 计入（存量账本的真值）；不认识的档位也计入（失败方向：多说一笔）")
    func nilAndUnknownCount() {
        #expect(LedgerEntryKind.counts(nil))
        #expect(LedgerEntryKind.counts("someFutureKind"))
        #expect(LedgerEntryKind.counts(""))
        // 大小写敏感：rawValue 是我们自己的标识符，不做模糊匹配
        //（模糊匹配会让「TopUp」这种手改出来的串静默变成一次排除）。
        #expect(LedgerEntryKind.counts("TopUp"))
        #expect(LedgerEntryKind.counts("topUp") == false)
    }

    @Test("入库归一：trim + 空串折 nil，但**不认识的串原样保住**")
    func normalizationKeepsUnknownKinds() throws {
        let m = try makeManager()
        let a = try m.save(amount: 1, currency: "GBP", merchant: "A",
                           entryKind: "  ").transaction
        #expect(a.entryKind == nil)
        let b = try m.save(amount: 2, currency: "GBP", merchant: "B",
                           entryKind: "  topUp  ").transaction
        #expect(b.entryKind == "topUp")
        // ⭐ 这一条是「别替未来的自己删数据」那块碑的读者。
        let c = try m.save(amount: 3, currency: "GBP", merchant: "C",
                           entryKind: "someFutureKind").transaction
        #expect(c.entryKind == "someFutureKind")
        #expect(c.countsTowardSpending)
    }

    /// ⭐ R-T 之后这条测的东西**变强了**：`quantity` / `unit` 从「这个方法结构上碰不到」
    /// 变成「传 `.keep` 才不碰」—— 于是这一条现在是 `FieldEdit.keep` 那一支的读者。
    /// ⛔ 别把这里的 `.keep` 改成 `.set(nil)` 去「顺手清干净」：那正是这条要挡的事故。
    @Test("编辑一笔账不碰 V5 剩下那几格 ——「不传就别动」，⛔ 不许静默清空")
    func editingPreservesV5Columns() throws {
        let m = try makeManager()
        let tx = try m.save(amount: 100, currency: "GBP", merchant: "星巴克卡",
                            category: "其他",
                            entryKind: LedgerEntryKind.topUp.rawValue,
                            settledAt: nil, accountName: "星巴克卡",
                            project: "2026 旅行", quantity: 3, unit: "次").transaction
        _ = try m.updateTransaction(tx, amount: 120, currency: "GBP", merchant: "星巴克卡",
                                    date: tx.date, category: "其他", cardName: nil,
                                    note: "改了金额",
                                    entryKind: .keep, accountName: .keep,
                                    quantity: .keep, unit: .keep,
                                    rememberRule: false)
        #expect(tx.amount == 120)
        #expect(tx.entryKind == LedgerEntryKind.topUp.rawValue, "编辑把档位清掉了")
        #expect(tx.accountName == "星巴克卡")
        #expect(tx.project == "2026 旅行")
        #expect(tx.quantity == 3)
        #expect(tx.unit == "次")
        #expect(tx.countsTowardSpending == false)
    }
}

// MARK: - ② inventory：全 App 聚合口径逐个对拍

/// ⭐⭐ **这份清单就是 D-F 的验收表。**
///
/// 每一格 = 一个真实的聚合口径 + 一句裁定。⛔ 别把「含全部行」那几格删掉 ——
/// 它们不是漏网之鱼，是**逐条拍过板的裁定**，写在这里正是为了让下一个人
/// 看见「这一处是故意的」而不是又去接一遍判据。
@MainActor
struct SpendingBasisInventoryTests {

    /// 月窗口钉死（同 `RecurringTemplateKindBasisTests` / `DataLayerV2Tests.DueTemplatesTotalTests`
    /// 上那两段碑，⛔ 别走默认实参）。
    ///
    /// ⚠️ **这里不是假想**（2026-08-24 R-AI 批二，命令行探针逐 `startDay` 实跑本文件的夹具）。
    /// 下面那三条 period 断言原来走默认实参，一路通到 `MonthPeriod.current` → `UserDefaults.standard`，
    /// 而单测跑在**测试宿主 App 的模拟器沙箱**里。
    ///
    /// ⚠️ **下面这组数是 2026-08-24 的历史快照，跑在改判前那套口径上**（那时 `expectedNet`
    /// 还是 52）—— ⛔ 别拿它当今天的回归判据，⭐ 也别把它抹掉：它证的是「默认实参会让
    /// 月窗口跟着脏 `startDay` 漂」，那条结论**与口径无关、今天照旧成立**。
    /// 当日实测（合计 / delta，期望都是 52）——
    /// `sd=1` → 52 / 52 绿；**`sd=2` → 22 / −8 🔴**；**`sd=3`/`4`/`5` → 45 / 45 🔴**；
    /// `sd=6…28` → 52 / 52 全绿。
    /// 换四个月份（2026-02 闰月边 / 2026-03 / 2025-12 / 2026-10 含夏令时切换月）红档一模一样。
    /// 已知那台脏机的 `monthPeriodStartDay = 25` 正好落在绿档，所以 §7-76 那轮的 A/B
    /// **结构上就照不出这三条**。
    ///
    /// ⭐ 这一格问的是「哪些行不计入合计」，与月周期设置一点关系都没有 ——
    /// 钉死自然月不是削弱断言，是**去掉一个本来就不该在场的自由度**。
    private let naturalMonth = MonthPeriod.natural

    /// 接判据的**金额**口径。
    /// ⚠️ 名字里那句「排除不计入行」是 R-L 的说法 —— 两批改判之后，
    /// 这些口径**同时**在排除两档、收进三档，判据仍是同一个。
    @Test("排除档：manager 五个公开口 + 两个 delta + 趋势，全部只认 52（v7）；洞察那一格另判")
    func moneyAggregatesExcludeNonSpendingRows() throws {
        let m = try makeManager()
        try seedAllKinds(m)
        let now = anchorDay(1)

        func onlyTotal(_ totals: [(currency: String, total: Double)],
                       _ label: String) {
            #expect(totals.count == 1, "\(label)：币种桶数不对 \(totals)")
            let got = totals.first?.total ?? .nan
            #expect(abs(got - expectedNet) < 0.001,
                    "\(label) = \(got)，期望 \(expectedNet)（差额落在那 \(excludedSum) 里 = 有一处漏接判据）")
        }

        // 1-2 自然月 / 3-4 账单周期（两档窗口共用 `amounts(in:)` 那道咽喉）
        onlyTotal(m.monthTotals(inMonthOf: now), "monthTotals")
        onlyTotal(TransactionManager.asTotals(m.monthAmounts(inMonthOf: now)), "monthAmounts")
        onlyTotal(m.periodTotals(containing: now, startDay: naturalMonth), "periodTotals")
        onlyTotal(TransactionManager.asTotals(m.periodAmounts(containing: now,
                                                              startDay: naturalMonth)),
                  "periodAmounts")
        // 5 任意区间（查动词的取数口）
        let range = TransactionManager.monthRange(of: now)
        onlyTotal(TransactionManager.asTotals(m.rangeAmounts(from: range.start, to: range.end)),
                  "rangeAmounts")

        // 6-7 两个 delta：上一期没有账 → 差额就是本期净额。
        let mom = m.monthOverMonthDelta(inMonthOf: now)
        #expect(abs((mom.first(where: { $0.currency == "GBP" })?.delta ?? .nan) - expectedNet) < 0.001,
                "monthOverMonthDelta 没继承判据：\(mom)")
        let pop = m.periodOverPeriodDelta(containing: now, startDay: naturalMonth)
        #expect(abs((pop.first(where: { $0.currency == "GBP" })?.delta ?? .nan) - expectedNet) < 0.001,
                "periodOverPeriodDelta 没继承判据：\(pop)")

        // 8 逐月趋势（自己一趟 fetch，够不着咽喉 —— 必须手接）
        let bars = m.monthlyNetTotals(endingIn: now, currency: "GBP", months: 3)
        let thisBar = bars.last?.total ?? .nan
        #expect(abs(thisBar - expectedNet) < 0.001, "monthlyNetTotals 没接判据：\(bars)")

        // 9 保存洞察：判据同一条。v7（T）：借出不算花掉 ⇒ 那笔 +200 借出⛔ 不触发「本月最大一笔」
        //   （1.0 2026-09-09 改判后这里期望 `.largestThisMonth(200, GBP)`；v7 回到改判前的 `== nil`）。
        let loanRow = m.rangeTransactions(from: range.start, to: range.end)
            .first { LedgerQueryKind.loan.matches(stored: $0.entryKind) && $0.amount > 0 }
        #expect(loanRow != nil, "夹具里那笔 +200 借出不见了 —— 这条读者就没在测它要测的东西")
        if let loanRow {
            #expect(m.saveInsightFact(for: loanRow) == nil, "v7：借出不算花掉，却触发了一句洞察")
        }

        // 阴性对照（同一条判据的另一边）：**充值**照旧一句都不出 ——
        // 那 £100 只是挪进卡里，「本月最大一笔消费」说的不是它。
        let topUp = m.rangeTransactions(from: range.start, to: range.end)
            .first { $0.entryKind == LedgerEntryKind.topUp.rawValue }
        #expect(topUp != nil, "夹具里那笔 +100 充值不见了")
        if let topUp {
            #expect(m.saveInsightFact(for: topUp) == nil, "充值触发了一句「本月最大一笔」")
        }
    }

    /// `ReviewDigest` 一族逐格对拍判据（hero / 分类桶 / 商户榜 / 最大一笔）。
    ///
    /// ⚠️ 名字里原来写着「排除不计入行」—— 2026-09-09 改判之后这一族里**两格的答案
    /// 从「排除」变成了「收进来」**（商户榜多了张三、最大一笔换成他那 £200），
    /// 所以标题改成中性的「逐格对拍判据」：这条测试钉的一直是**同一条判据**，
    /// ⛔ 不是「越少越对」。
    @Test("判据一致：ReviewDigest 的 hero / 分类桶 / 商户榜 / 最大一笔与合计同一批行")
    func reviewDigestExcludesNonSpendingRows() throws {
        let m = try makeManager()
        try seedAllKinds(m)
        let range = TransactionManager.monthRange(of: anchorDay(1))
        let rows = m.rangeTransactions(from: range.start, to: range.end).map {
            ReviewRow(amount: $0.amount, currencyCode: $0.currencyCode,
                      merchant: $0.merchant, category: $0.category,
                      date: $0.date, createdAt: $0.createdAt, entryKind: $0.entryKind,
                      splitTag: nil)
        }
        let digest = ReviewDigest.make(rows: rows, previousRows: [], target: "GBP", table: nil)

        // hero（`netAmounts`）
        #expect(digest.totals.count == 1)
        #expect(abs((digest.totals.first?.total ?? .nan) - expectedNet) < 0.001,
                "回顾页 hero 没接判据：\(digest.totals)")
        // 分类桶：六笔「其他」里五笔不计入（充值 100 / 借出 200 / 回款 −60 / 存入 40 / 垫付 70），
        // 只有不认识的档位 +7 计入 ⇒ **7**（v7；1.0 两批改判后是 217）。
        let buckets = ReviewDigest.categoryNetTotals(
            rows: rows.map { (category: $0.category, currency: $0.currencyCode,
                              amount: $0.amount, entryKind: $0.entryKind) })
        let other = buckets.first { $0.category == "其他" }
        #expect(other?.total == 7, "分类桶里混进了不计入的行：\(String(describing: other))")
        // 商户榜：只收**正支出且计入**的行 ⇒ 口袋族那两家（「星巴克卡」「存钱罐」）
        // 一个都不许上榜。
        let merchants = ReviewDigest.topMerchants(rows: rows, limit: 10).map(\.merchant)
        #expect(!merchants.contains("星巴克卡"))
        #expect(!merchants.contains("存钱罐"))
        // v7（T）：垫付 / 借出都不算花掉 ⇒ 「差旅垫付」「张三」都⛔ 不上榜（1.0 两批改判后这两句是 `contains`）。
        //    榜与 hero 出自同一批行（宪章⑨）—— 这是断言的意图，答案随口径回到改判之前。
        #expect(!merchants.contains("差旅垫付"), "v7：垫付不算花掉，却上了商户榜")
        #expect(!merchants.contains("张三"), "v7：借出不算花掉，却上了商户榜")
        // 最大一笔：**Pret £30**（v7；1.0 改判后是张三 £200）—— 与 hero 同一批行。
        #expect(digest.largest?.row.merchant == "Pret",
                "最大一笔与合计口径分家了：\(String(describing: digest.largest?.row.merchant))")
        #expect(digest.largest?.row.amount == 30)

        // ⭐ 含全部行的三格（裁定在 `compose`：它们数的是**记账动作**）。
        #expect(digest.count == 9, "回顾页笔数应当含全部行（含不计入的）")
        #expect(digest.daysLogged >= 1)
    }

}

// MARK: - ③ 导出与往返

@MainActor
struct SpendingBasisExportTests {

    @Test("V5 六格导出 → 解码 → 导入，逐格无损（含不认识的档位）")
    func v5ColumnsRoundTrip() throws {
        let m = try makeManager()
        let settled = anchorDay(3)
        let saved = try m.save(amount: 70, currency: "GBP", merchant: "差旅垫付",
                               date: anchorDay(4), category: "其他",
                               entryKind: LedgerEntryKind.reimbursable.rawValue,
                               settledAt: settled, accountName: "公司卡",
                               project: "2026 出差", quantity: 2.5, unit: "L").transaction
        _ = try m.save(amount: 7, currency: "GBP", merchant: "未来版本",
                       date: anchorDay(4), category: "其他",
                       entryKind: "someFutureKind").transaction

        let snapshot = try LedgerExport.snapshot(context: m.context)
        #expect(snapshot.formatVersion == 10)
        let data = try LedgerExport.makeEncoder().encode(snapshot)
        let decoded = try LedgerImport.decode(data)

        let entry = try #require(decoded.transactions.first { $0.id == saved.id })
        #expect(entry.entryKind == LedgerEntryKind.reimbursable.rawValue)
        #expect(abs(entry.settledAt!.timeIntervalSince(settled)) < 1)
        #expect(entry.accountName == "公司卡")
        #expect(entry.project == "2026 出差")
        #expect(entry.quantity == 2.5)
        #expect(entry.unit == "L")
        // ⭐ 不认识的档位原样出、原样回（⛔ 别替未来的自己删数据）。
        #expect(decoded.transactions.contains { $0.entryKind == "someFutureKind" })

        // 导进一个空库：逐格必须一模一样。
        let fresh = try makeManager()
        let result = try fresh.importSnapshot(decoded)
        #expect(result.transactionsBad == 0)
        let imported = try fresh.context.fetch(FetchDescriptor<Transaction>())
        let back = try #require(imported.first { $0.id == saved.id })
        #expect(back.entryKind == LedgerEntryKind.reimbursable.rawValue)
        #expect(back.accountName == "公司卡")
        #expect(back.project == "2026 出差")
        #expect(back.quantity == 2.5)
        #expect(back.unit == "L")
        #expect(abs(back.settledAt!.timeIntervalSince(settled)) < 1)
        // v7（T）：这一行是 `reimbursable`，v7 里报销族不算花掉 ⇒ 回到 `== false`（1.0 2026-09-12 改判后是 true）。
        //    ⭐ 断言的意图没变 —— 它钉的是「往返之后判据给的答案与往返前一样」。
        #expect(back.countsTowardSpending == false)
    }

    @Test("v4 旧备份读进来：六格全 nil、每一笔照旧计入（往返零漂移）")
    func legacyBackupStillLoads() throws {
        // 手写一份 v4 形态的 JSON（没有那六列）—— 这就是用户换机那天手上那份文件。
        let json = """
        {"formatVersion":4,"exportedAt":"2026-08-17T10:00:00Z","categories":["餐饮"],
         "rules":[],"templates":[],
         "transactions":[{"id":"\(UUID().uuidString)","amount":12.5,"currencyCode":"GBP",
           "merchant":"Pret","date":"2026-08-01T09:00:00Z","category":"餐饮",
           "createdAt":"2026-08-01T09:00:00Z","note":"旧备份"}]}
        """
        let decoded = try LedgerImport.decode(Data(json.utf8))
        #expect(decoded.formatVersion == 4)
        let entry = try #require(decoded.transactions.first)
        #expect(entry.entryKind == nil)
        #expect(entry.settledAt == nil)
        #expect(entry.accountName == nil)
        #expect(entry.project == nil)
        #expect(entry.quantity == nil)
        #expect(entry.unit == nil)

        let m = try makeManager()
        _ = try m.importSnapshot(decoded)
        let rows = try m.context.fetch(FetchDescriptor<Transaction>())
        #expect(rows.count == 1)
        let dropped = rows.filter { !$0.countsTowardSpending }
        #expect(dropped.isEmpty, "旧备份导进来之后有账掉出了合计 —— 往返改了数")
        #expect(rows.first?.note == "旧备份")
    }
}

// MARK: - ④ 周期账模板那一列（V6，2026-08-19 轮 R-R）
//
// ⭐⭐ **这一段是 R-R 四格口径裁定的会红读者。** 四格给的答案**不一样**，
// 而这恰恰是本轮最容易被下一个人「顺手统一」掉的东西 —— 所以逐格写下来：
//
// | 这一格 | 含不含充值/存入的模板 | 一句话理由 |
// |---|---|---|
// | 「待付」`upcomingRecurringTotal` | **含** | 它问的是「还有多少钱要从账户里**扣**走」，不是「花了多少」 |
// | 「到期待确认」`dueTemplates(Total)` | **含** | 待办清单；筛掉 = 那条模板永远进不了确认 sheet，功能当场死 |
// | 「固定支出年化」`RecurringAnnualized` | **不含** | 它问的是「一年在这些**支出**上花多少」，存进存钱目标不是支出 |
// | 到期确认落下的那一笔 | 档位原样带走 | 之后它就是一笔普通 `Transaction`，全 App 的判据自己接住 |
//
// ⇒ 通则（⛔ 别再逐轮重推）：**「扣款」口径含全部档位，「花掉」口径接判据。**

@MainActor
struct RecurringTemplateKindBasisTests {

    private let cal = Calendar.current

    /// 固定日期（同 `DueTemplatesTotalTests` 那条纪律：⛔ 别跟着「今天是几号」漂）。
    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 9) throws -> Date {
        try #require(cal.date(from: DateComponents(year: y, month: m, day: d, hour: h)))
    }

    /// 月窗口也钉死（同 `DueTemplatesTotalTests` 上那段碑，⛔ 别走默认实参）。
    /// 这一格问的是「充值/存入算不算进待付」，与月周期设置无关 —— 而默认实参会让
    /// 模拟器沙箱里残留的 `monthPeriodStartDay` 悄悄改掉月窗口。
    /// 这里**不是假想**：下面 `upcomingIncludesEveryKind` 的 `今天 8/1 · 到期 8/20`，
    /// 在「每月 2 日起」档下窗口是 `7/2–8/2`、下界 `max(7/2, 8/2) = 8/2` 撞上界 ⇒ 整格返回空，
    /// 1130 那条断言当场变红 —— 与 R-AG 那次假红是同一条链，只是触发值不同。
    private let naturalMonth = MonthPeriod.natural

    /// 一本三条模板的账：房租（普通）+ 存钱（存入）+ 交通卡（充值），全部同币种同周期。
    @MainActor
    private func seedThree(_ m: TransactionManager, due: Date) throws {
        _ = try m.addTemplate(merchant: "房租", amount: 900, currency: "GBP",
                              categoryName: "日用",
                              period: RecurringTemplate.periodMonthly, nextDueDate: due)
        _ = try m.addTemplate(merchant: "存钱", amount: 200, currency: "GBP",
                              categoryName: "其他",
                              period: RecurringTemplate.periodMonthly, nextDueDate: due,
                              entryKind: LedgerEntryKind.savingsDeposit.rawValue)
        _ = try m.addTemplate(merchant: "交通卡", amount: 30, currency: "GBP",
                              categoryName: "交通",
                              period: RecurringTemplate.periodMonthly, nextDueDate: due,
                              entryKind: LedgerEntryKind.topUp.rawValue)
    }

    /// ⭐ 「待付」**含全部档位**。
    ///
    /// 它挡的那句假话：一个只有存钱 standing order 的用户，在被划走 £200 的前一天，
    /// 屏幕上写着「这个月剩下的日子没有要扣的」—— 一句**可以被银行账单当场证伪**的话，
    /// 而屏幕上没有任何线索（本仓失败方向纪律：**宁可多说一笔，不可少说一笔**）。
    @Test("「待付」含充值/存入的模板 —— 它问的是「还有多少要扣」，不是「还要花多少」")
    func upcomingIncludesEveryKind() throws {
        let m = try makeManager()
        let today = try date(2026, 8, 1)
        try seedThree(m, due: try date(2026, 8, 20))

        let upcoming = m.upcomingRecurringTotal(inMonthOf: today, asOf: today,
                                                startDay: naturalMonth)
        #expect(upcoming.map(\.currency) == ["GBP"])
        // 900 + 200 + 30 = 1130。⛔ 不是 900。
        #expect(upcoming.first?.total == 1130,
                "「待付」把充值/存入筛掉了 —— 那两笔钱确实会从账户里出去")

        // 逐期形态（折算档的入参）也是同一批期次。
        let amounts = m.upcomingRecurringAmounts(inMonthOf: today, asOf: today,
                                                 startDay: naturalMonth)
        #expect(amounts.count == 1)
        #expect(amounts.first?.amounts.count == 3)
    }

    /// ⭐⭐ 「到期待确认」**含全部档位** —— 这一格是四格里唯一「筛了就把功能弄死」的。
    ///
    /// 筛掉之后那条模板永远不出现在到期横幅、也进不了 `RecurringDueSheet`，
    /// 而 `logDueTemplate` 的 App 内唯一调用点就在那张 sheet 里 ⇒ 它再也无法被确认入账。
    /// ⚠️ 笔数与金额**必须同源**，所以两个断言写在一起：筛一个不筛另一个 =
    /// 横幅上「2 笔 · £930」而 sheet 里列着 3 行。
    @Test("「到期待确认」含全部档位 —— 笔数与金额同源，筛掉就再也确认不了")
    func dueListAndTotalIncludeEveryKind() throws {
        let m = try makeManager()
        let today = try date(2026, 8, 20)
        try seedThree(m, due: try date(2026, 8, 15))

        #expect(m.dueTemplates(asOf: today).count == 3,
                "到期清单丢了模板 —— 丢掉的那条从此无法被确认入账")
        let total = m.dueTemplatesTotal(asOf: today)
        #expect(total.map(\.currency) == ["GBP"])
        #expect(total.first?.total == 1130)
    }

    /// ⭐ 「固定支出年化」**接判据** —— 与上面两格相反，那不是自相矛盾。
    @Test("「固定支出年化」排除充值/存入 —— 它问的是「一年在支出上花多少」")
    func annualisedExcludesNonSpendingKinds() throws {
        let m = try makeManager()
        try seedThree(m, due: try date(2026, 8, 20))

        let totals = RecurringAnnualized.totals(m.allTemplates())
        #expect(totals.map(\.currency) == ["GBP"])
        // 只有房租：900 × 12 = 10,800。⛔ 不是 1130 × 12 = 13,560。
        #expect(totals.first?.total == 10_800,
                "存钱/充值混进了年化 —— 那个数会把用户推向退掉自己的存钱计划")
        #expect((m.allTemplates()).filter(RecurringAnnualized.isCounted).count == 1)
    }

    /// ⭐⭐ **端到端：模板 → 到期确认 → 落库那一笔 → 全 App 的合计口径。**
    ///
    /// 这一条把 R-R 的整条链串起来 —— ⛔ 别把它拆成三条只验一段的测试：
    /// 只验「模板存下了 kind」的测试对「`logDueTemplate` 忘了传它」是瞎的，
    /// 而那正是这条链上最容易漏的一环。
    @Test("到期确认：档位跟着走进落库那一笔，且不进「已花」")
    func confirmingCarriesTheKindIntoTheLedger() throws {
        let m = try makeManager()
        let due = try date(2026, 8, 15)
        try seedThree(m, due: due)

        var logged: [String: Transaction] = [:]
        for template in m.dueTemplates(asOf: try date(2026, 8, 20)) {
            logged[template.merchant] = try m.logDueTemplate(template).transaction
        }
        #expect(logged.count == 3)
        #expect(logged["房租"]?.entryKind == nil)
        #expect(logged["房租"]?.countsTowardSpending == true)
        #expect(logged["存钱"]?.entryKind == LedgerEntryKind.savingsDeposit.rawValue)
        #expect(logged["存钱"]?.countsTowardSpending == false)
        #expect(logged["交通卡"]?.entryKind == LedgerEntryKind.topUp.rawValue)
        #expect(logged["交通卡"]?.countsTowardSpending == false)

        // ⭐ 会师：那个月的「已花」只有房租 900。⛔ 不是 1130。
        let totals = m.monthTotals(inMonthOf: due)
        #expect(totals.map(\.currency) == ["GBP"])
        #expect(totals.first?.total == 900,
                "充值/存入混进了当月合计 —— 正是 R-L 花一整个 schema 版本修掉的那句谎话")
    }

    /// 写入口的两条归一：空白折 nil、**不认识的串原样保住**（⛔ 不校验值域）。
    @Test("模板写入口：空白折 nil，不认识的档位串原样落库")
    func writePathNormalisesButNeverValidates() throws {
        let m = try makeManager()
        let due = try date(2026, 8, 20)

        let blank = try m.addTemplate(merchant: "A", amount: 1, currency: "GBP",
                                      period: RecurringTemplate.periodMonthly,
                                      nextDueDate: due, entryKind: "   ")
        #expect(blank.entryKind == nil)

        let future = try m.addTemplate(merchant: "B", amount: 1, currency: "GBP",
                                       period: RecurringTemplate.periodMonthly,
                                       nextDueDate: due,
                                       entryKind: "  somethingFromTheFuture  ")
        #expect(future.entryKind == "somethingFromTheFuture",
                "不认识的档位串被抹掉了 —— 那是替更新版本的用户删数据")
        // 不认识 = 计入（失败方向：宁可多说一笔）。
        #expect(LedgerEntryKind.counts(future.entryKind))
    }

    /// ⭐ `updateTemplate` 的 `.keep`：**不传就一个字节都不碰**。
    ///
    /// 它挡的那件事：档位那一行没显示（两个模块都关着）时，用户在模板页改一次金额
    /// 就会把一条充值模板静默改成普通消费 —— 屏幕上唯一的变化是那一行末尾的小箭头没了。
    @Test("编辑模板不传档位 = 不动它（⛔ 不许静默清空）")
    func updateKeepsTheKindByDefault() throws {
        let m = try makeManager()
        let due = try date(2026, 8, 20)
        let t = try m.addTemplate(merchant: "交通卡", amount: 30, currency: "GBP",
                                  period: RecurringTemplate.periodMonthly,
                                  nextDueDate: due,
                                  entryKind: LedgerEntryKind.topUp.rawValue)

        _ = try m.updateTemplate(t, merchant: "交通卡", amount: 45, currency: "GBP",
                                 categoryName: nil,
                                 period: RecurringTemplate.periodMonthly,
                                 nextDueDate: due, isActive: true)
        #expect(t.amount == 45)
        #expect(t.entryKind == LedgerEntryKind.topUp.rawValue, "改金额把档位顺手清空了")

        // 明确写 nil 才是「改回普通」——那是一个用户按得出来的动作。
        _ = try m.updateTemplate(t, merchant: "交通卡", amount: 45, currency: "GBP",
                                 categoryName: nil,
                                 period: RecurringTemplate.periodMonthly,
                                 nextDueDate: due, isActive: true,
                                 entryKind: .set(nil))
        #expect(t.entryKind == nil)
    }

    /// 导出往返：模板那一格无损（含不认识的串），v5 旧备份读进来是 nil。
    @Test("模板档位导出 → 解码 → 导入往返无损；v5 旧备份解出 nil")
    func templateKindRoundTrips() throws {
        let m = try makeManager()
        let due = try date(2026, 8, 20)
        try seedThree(m, due: due)
        _ = try m.addTemplate(merchant: "未来档", amount: 1, currency: "GBP",
                              period: RecurringTemplate.periodMonthly,
                              nextDueDate: due, entryKind: "somethingFromTheFuture")

        let snapshot = try LedgerExport.snapshot(context: m.context)
        #expect(snapshot.formatVersion == 10)
        let data = try LedgerExport.makeEncoder().encode(snapshot)
        let decoded = try LedgerImport.decode(data)

        let byMerchant = Dictionary(uniqueKeysWithValues:
            decoded.templates.map { ($0.merchant, $0.entryKind) })
        #expect(byMerchant["房租"] == .some(nil))
        #expect(byMerchant["存钱"] == LedgerEntryKind.savingsDeposit.rawValue)
        #expect(byMerchant["交通卡"] == LedgerEntryKind.topUp.rawValue)
        #expect(byMerchant["未来档"] == "somethingFromTheFuture")

        // 导进一本空账本：逐格落库。
        let fresh = try makeManager()
        _ = try fresh.importSnapshot(decoded)
        let restored = Dictionary(uniqueKeysWithValues:
            fresh.allTemplates().map { ($0.merchant, $0.entryKind) })
        #expect(restored["存钱"] == LedgerEntryKind.savingsDeposit.rawValue)
        #expect(restored["未来档"] == "somethingFromTheFuture")
        #expect(restored["房租"] == .some(nil))

        // v5 旧备份（模板那一段没有 entryKind）—— 解出 nil，⛔ 什么都不回填。
        let legacy = """
        {"formatVersion":5,"exportedAt":"2026-08-18T10:00:00Z","categories":[],
         "rules":[],"transactions":[],
         "templates":[{"id":"\(UUID().uuidString)","merchant":"房租","amount":900,
           "currency":"GBP","period":"monthly","nextDueDate":"2026-09-30T09:00:00Z",
           "isActive":true,"anchorDay":30}]}
        """
        let old = try LedgerImport.decode(Data(legacy.utf8))
        #expect(old.formatVersion == 5)
        #expect(try #require(old.templates.first).entryKind == nil)
        // 而 nil 在这一格的语义正是「照旧计入」—— 往返零漂移。
        #expect(LedgerEntryKind.counts(try #require(old.templates.first).entryKind))
    }
}
