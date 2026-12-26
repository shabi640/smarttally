//
//  LegacyViewStatics.swift
//  finance
//
//  ⚠️ 纯搬运（P0-A，2026-11-09）：两个已删除的 1.0 视图里，还被保留代码调用的静态纯函数，
//  原样放进同名命名空间（调用点一个字不用改；它们已经不是视图了）：
//    · `StoredValueBalance.countText`（原 `finance/StoredValueView.swift` §1，储值卡页随功能砍掉）——
//      `LogSentenceIntent` 的确认框印「次数」那一行在用；
//    · `TransactionRowView.rowValue`（原 `finance/TransactionListView.swift` 的账单行）——
//      `TransactionManager` 的逐月折算与 `WidgetSnapshotWriter` 的柱子在用。
//

import Foundation

enum StoredValueBalance {
    /// ⚠️⚠️ **它不是钱**（碑在 `Transaction.quantity`）：⛔ 不 `.formatted(.currency(`、
    /// ⛔ 不 `MoneyRounding.*`、⛔ 不 `SignedAmountText`、⛔ 不 `moneyBlur` ——
    /// 一节课不是一英镑，给它套上币种符号是「同一个数两种含义」那一族最容易犯的一次。
    /// ⚠️ 小数位 `0...2`：整数次印「20」而不是「20.00」（同 `LedgerCSV.quantityString`
    /// 的下限 0 位那条理由 —— 印成两位小数是把读数伪装成金额）；半节课（`0,5`）也印得出来。
    /// ⚠️ ⛔ **不给 `.locale(`**：数字跟**设备地区**，与全 App 每一个数同一条口径
    /// （⛔ 也不是 `LedgerCSV.quantityString` —— 那一份把 locale 钉死成 POSIX，
    /// 它是**文件契约**不是界面）。
    static func countText(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...2)))
    }
}

enum TransactionRowView {
    /// **一行账在屏幕上真正显示的那个数**（金额 + 币种）。
    ///
    /// 提成静态纯函数是因为它有**两个**调用点，而两处必须逐分相同：这一行本身，
    /// 以及日分段头右侧那串合计（`SearchResultsView.dayTotals` → `TransactionListView.dayTotals`）。
    /// 两处各写一份的后果实测过：多币种月份里段头写着原币「€39,00 · £12,00」、
    /// 底下的行却是折算后的 CNY，**两个数怎么加都对不上**（审计 §1-5）。
    /// 现在段头是「把这几行显示值加起来」，定义上不可能对不上。
    static func rowValue(amount: Double,
                         currency: String,
                         displayCurrency: String,
                         rateTable: ExchangeRateTable?) -> (amount: Double, code: String) {
        guard currency != displayCurrency,
              let rate = rateTable?.rate(from: currency, to: displayCurrency) else {
            return (amount, currency)
        }
        return (MoneyRounding.round(amount * rate, to: displayCurrency), displayCurrency)
    }
}
