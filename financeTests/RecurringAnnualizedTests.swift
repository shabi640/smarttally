//
//  RecurringAnnualizedTests.swift
//  financeTests
//
//  钉住「这些固定支出一年下来是多少」这份口径（`Services/RecurringAnnualized.swift`）。
//
//  每一条都对应一次**真的会静默给错数**的形状：
//   ① 三个周期的乘数（monthly ×12 / weekly ×52 / yearly ×1）—— 改一个数，
//      屏幕上那个年化额就静静地错了，而没有任何东西会报警；
//   ② **weekly = 52 而不是 365÷7**：带小数的周数会给出随年份变动（闰年还会变）的假精度；
//   ③ ⭐ **`categoryName == nil` 的模板一条都不许漏**（kickoff 订正⑲）——
//      「按订阅分类过滤」会把这些模板静默丢掉，于是那个数比真实值小；
//   ④ **暂停的不算**（这一年它不会扣钱），但它仍然算进模块的 footprint；
//   ⑤ ⭐ **永不跨币种求和**（宪章⑨）：多币种就是多行，⛔ 不合成一个数；
//   ⑥ 求和走**显示基准**（`MoneyRounding.displaySum`）—— 裸 `reduce(0,+)` 会让这一格
//      和别处按同一批模板算出来的数差一分钱。
//
//  ⚠️ 这个文件只碰纯函数，不建容器：`RecurringTemplate` 是 `@Model`，
//     但**不进 context 也能构造**，而这几条判据一个字都不需要库。
//

import Testing
import Foundation
@testable import finance

private func template(_ merchant: String,
                      _ amount: Double,
                      _ currency: String,
                      _ period: String,
                      category: String? = nil,
                      isActive: Bool = true,
                      kind: LedgerEntryKind? = nil) -> RecurringTemplate {
    RecurringTemplate(merchant: merchant,
                      amount: amount,
                      currency: currency,
                      categoryName: category,
                      period: period,
                      nextDueDate: Date(timeIntervalSince1970: 1_800_000_000),
                      isActive: isActive,
                      entryKind: kind?.rawValue)
}

struct RecurringAnnualizedTests {

    @Test("三个周期的乘数：12 / 52 / 1")
    func occurrencesPerYear() {
        #expect(RecurringAnnualized.occurrencesPerYear(RecurringTemplate.periodMonthly) == 12)
        // ⛔ 别改成 52.1775（365÷7）：年化是量级答案，不是结算。
        #expect(RecurringAnnualized.occurrencesPerYear(RecurringTemplate.periodWeekly) == 52)
        #expect(RecurringAnnualized.occurrencesPerYear(RecurringTemplate.periodYearly) == 1)
        // 未知周期按月（合法值由写入口校验，这里只是防御）。
        #expect(RecurringAnnualized.occurrencesPerYear("fortnightly") == 12)
    }

    @Test("单币种：三种周期一起加")
    func singleCurrencyTotal() {
        let totals = RecurringAnnualized.totals([
            template("Netflix", 9.99, "GBP", RecurringTemplate.periodMonthly),   // 119.88
            template("Bins", 4.00, "GBP", RecurringTemplate.periodWeekly),       // 208.00
            template("Insurance", 240.00, "GBP", RecurringTemplate.periodYearly) // 240.00
        ])
        #expect(totals.count == 1)
        #expect(totals[0].currency == "GBP")
        #expect(totals[0].total == 567.88)
    }

    /// ⭐ 订正⑲ 那条：`categoryName` 是 nil 的模板**照样算**。
    /// 这条测试是「按订阅分类过滤」那条错路的唯一读者 —— 谁哪天加了分类过滤，它会红。
    @Test("没有分类的模板一条都不漏")
    func uncategorisedTemplatesCount() {
        let withCategory = template("Netflix", 10, "GBP", RecurringTemplate.periodMonthly,
                                    category: "娱乐")
        let withoutCategory = template("房租", 800, "GBP", RecurringTemplate.periodMonthly)
        #expect(withoutCategory.categoryName == nil)

        let totals = RecurringAnnualized.totals([withCategory, withoutCategory])
        #expect(totals.count == 1)
        #expect(totals[0].total == (10 + 800) * 12)
        #expect(([withCategory, withoutCategory]).filter(RecurringAnnualized.isCounted).count == 2)
    }

    /// ⭐ 宪章⑨：永不跨币种求和。多币种 = 多行。
    @Test("多币种分列，绝不相加")
    func currenciesNeverMerge() {
        let totals = RecurringAnnualized.totals([
            template("Netflix", 10, "GBP", RecurringTemplate.periodMonthly),   // 120 GBP
            template("Spotify", 10, "EUR", RecurringTemplate.periodMonthly),   // 120 EUR
            template("Gym", 50, "CHF", RecurringTemplate.periodYearly)         // 50 CHF
        ])
        #expect(totals.count == 3)
        #expect(Set(totals.map(\.currency)) == ["GBP", "EUR", "CHF"])
        // 排序：净额降序，并列按币种码升序（与 `sortedByAmounts` 同款 ——
        // 同一页上下两格的币种顺序必须一致）。
        #expect(totals[0].total == 120)
        #expect(totals[1].total == 120)
        #expect(totals[0].currency == "EUR")   // 并列时 EUR < GBP
        #expect(totals[1].currency == "GBP")
        #expect(totals[2].currency == "CHF")
        #expect(totals[2].total == 50)
    }

    @Test("币种大小写与空格归一（同 upcomingRecurringAmounts 那条线）")
    func currencyCodeIsNormalised() {
        let totals = RecurringAnnualized.totals([
            template("A", 10, " gbp ", RecurringTemplate.periodMonthly),
            template("B", 10, "GBP", RecurringTemplate.periodMonthly)
        ])
        #expect(totals.count == 1)
        #expect(totals[0].currency == "GBP")
        #expect(totals[0].total == 240)
    }

    @Test("空币种的模板跳过（它没有一个印得上屏的单位）")
    func emptyCurrencyIsSkipped() {
        let totals = RecurringAnnualized.totals([
            template("A", 10, "   ", RecurringTemplate.periodMonthly),
            template("B", 10, "GBP", RecurringTemplate.periodMonthly)
        ])
        #expect(totals.count == 1)
        #expect(totals[0].currency == "GBP")
        // 计数与求和**同一条判据**（否则会出现「0 个模板却有一个数」这种句子）。
        #expect(([
            template("A", 10, "   ", RecurringTemplate.periodMonthly),
            template("B", 10, "GBP", RecurringTemplate.periodMonthly)
        ]).filter(RecurringAnnualized.isCounted).count == 1)
    }

    /// 周期性**入账**（负数模板，例如按月退的税）：符号原样带着走。
    @Test("负数模板年化后仍然是负数")
    func refundsStayNegative() {
        let totals = RecurringAnnualized.totals([
            template("退税", -30, "GBP", RecurringTemplate.periodMonthly)
        ])
        #expect(totals.count == 1)
        #expect(totals[0].total == -360)
    }

    /// ⭐ 显示基准求和：逐笔取整再相加。裸 `reduce(0,+)` 在这组数上会给出
    /// 一个带浮点尾巴的数，而屏幕上印的是取整后的值 —— 两处就此差一分钱。
    @Test("求和走显示基准，不留浮点尾巴")
    func sumUsesDisplayBasis() {
        let totals = RecurringAnnualized.totals([
            template("A", 0.07, "GBP", RecurringTemplate.periodMonthly),   // 0.84
            template("B", 9.99, "GBP", RecurringTemplate.periodMonthly)    // 119.88
        ])
        #expect(totals.count == 1)
        #expect(totals[0].total == 120.72)
        // 逐字节：不是 120.72000000000001 之类。
        #expect(String(format: "%.10f", totals[0].total) == "120.7200000000")
    }

    @Test("一条模板都没有时是空数组（视图据此整段不渲染）")
    func emptyInputGivesEmptyOutput() {
        #expect(RecurringAnnualized.totals([]).isEmpty)
        #expect(([]).filter(RecurringAnnualized.isCounted).count == 0)
    }

    // MARK: - V6 档位（2026-08-19 轮 R-R）

    /// ⭐⭐ **这一条是整轮 R-R 在「年化」这一格上的唯一读者。**
    ///
    /// 它挡的那句话：一条「每月自动存 £200 进存钱目标」的模板混进年化，
    /// 屏幕上就会写着「一年的固定支出 £13,200」，而其中 £2,400 是**存给自己的钱** ——
    /// 那个数把用户推向**退掉自己的存钱计划**。
    /// ⛔ 判据必须转调 `LedgerEntryKind.counts`，别在 `RecurringAnnualized` 里
    /// 写 `entryKind == "topUp"` 那种字符串比较。
    @Test("充值 / 存入档的模板不进年化 —— 那不是「支出」")
    func excludedKindsAreNotAnnualised() {
        let rent = template("房租", 900, "GBP", RecurringTemplate.periodMonthly)
        let savings = template("存钱", 200, "GBP", RecurringTemplate.periodMonthly,
                               kind: .savingsDeposit)
        let topUp = template("交通卡", 30, "GBP", RecurringTemplate.periodMonthly,
                             kind: .topUp)

        let totals = RecurringAnnualized.totals([rent, savings, topUp])
        #expect(totals.count == 1)
        #expect(totals[0].currency == "GBP")
        // 只有房租：900 × 12 = 10,800。⛔ 不是 (900+200+30)×12 = 13,560。
        #expect(totals[0].total == 10_800)
        // 计数与求和**同一条判据**（`isCounted`）——「3 个模板却只算了 1 条的数」是假话。
        #expect(([rent, savings, topUp]).filter(RecurringAnnualized.isCounted).count == 1)
    }

    /// nil（= 全部存量模板的真值）与**不认识的档位串**都照旧计入。
    ///
    /// ⭐ 后一半是 `LedgerEntryKind` 文件头那条失败方向在这一格上的落点：
    /// 一份来自更新版本的备份带着这里还不认识的档位串时，**多说一笔**（年化偏大、
    /// 那条模板在屏幕上在场可点）远好过**少说一笔**（它从数字里静默消失、用户永远发现不了）。
    @Test("nil 与不认识的档位串都照旧计入年化（失败方向：宁可多说一笔）")
    func nilAndUnknownKindsStillCount() {
        let plain = template("房租", 900, "GBP", RecurringTemplate.periodMonthly)
        #expect(plain.entryKind == nil)
        let future = template("未来档", 100, "GBP", RecurringTemplate.periodMonthly)
        future.entryKind = "somethingFromTheFuture"

        let totals = RecurringAnnualized.totals([plain, future])
        #expect(totals.count == 1)
        #expect(totals[0].total == 12_000)          // (900 + 100) × 12
        #expect(([plain, future]).filter(RecurringAnnualized.isCounted).count == 2)
    }

    /// ⭐⭐ **档位名单的往返不变量** —— 这一条挡的是一次「加一档就静默改档」的事故。
    ///
    /// 模板表单里那颗选择器的选项是 `selectableKinds`（`[LedgerEntryKind]`），
    /// 而选项的名字与 tag 走 AI 侧那张词表（`LedgerQueryKind`），翻译在 `LedgerKindBridge`。
    /// 那张翻译表有一处**刻意的不对称**：`loanOut` / `loanRepay` 两档都映射到 `.loan`，
    /// 而 `.loan` 的写侧**一律落 `loanOut`**。
    /// ⇒ 谁哪天把 `.loanRepay` 加进 `selectableKinds`，用户选了「借还款」、库里落的却是
    ///   `loanOut` —— 一次**静默改档**，而屏幕上什么都看不出来。这条测试会先红。
    /// v7（T，2026-11-09）：模板能选的档位只剩「自动进账」（契约 §1.2、`RecurringTemplate.selectableKinds` 的 v7 碑：
    /// 储值卡已砍、存钱换成金库）。1.0 这条钉的是 `[.topUp, .savingsDeposit]` 两档都能经 AI 侧词表原样往返；
    /// v7 的 `income` 在 AI 侧词表里**故意**没有对应档（`LedgerQueryKind.fromStored` 返回 nil = 进不了掌柜的批量筛选，
    /// DATA-NOTES ⑧-1），所以往返那半句改成钉这个现状。
    @Test("v7：selectableKinds 只有自动进账一档；它不算花掉、AI 侧词表里没有它")
    func selectableKindsRoundTrip() throws {
        #expect(RecurringTemplate.selectableKinds == [.income])
        for stored in RecurringTemplate.selectableKinds {
            #expect(stored.countsTowardSpending == false)
            #expect(LedgerQueryKind.fromStored(stored.rawValue) == nil)
        }
    }

}
