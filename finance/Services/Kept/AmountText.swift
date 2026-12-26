//
//  AmountText.swift
//  finance
//
//  ⚠️ 纯搬运（P0-A，2026-11-09）：从已删除的 `finance/DesignSystem.swift` 搬来两个 1.0 组件里
//  **非 UI 的静态纯函数**，名字保留成同名 `enum`，调用点（intent 回执、掌柜的服务、widget 快照）
//  一个字不用改：
//    · `SignedAmountText.string / spoken`（原是 `struct SignedAmountText: View` 的静态成员；
//      视图那一半 —— 字号档、退款色、≈ 记号槽、`.moneyBlur()` —— 随 1.0 UI 一起删了）；
//    · `CategoryChip.displayName`（原是 `struct CategoryChip: View` 的静态成员）+ 它读的哨兵值
//      `uncategorizedName`（原住 `CategoryStyle.uncategorizedName`，值逐字相同）。
//  函数体与原文逐字相同；v7 的金额显示走 `STMoney`（契约 §6），新代码别再往这里加东西。
//

import Foundation

/// 金额文本的串（退款感知）。见文件头：原 `SignedAmountText` 视图的静态那一半。
enum SignedAmountText {

    /// 纯文本版（拼进别的字符串时用）："+£42.28" / "£42.28"。
    ///
    /// `showsPositiveSign: false` 时改印**自然负号**（`-£42.28`，负号由 locale 给）——
    /// 判据与那一格属性上的碑逐字相同，⛔ 别在调用点自己拼号。
    static func string(_ value: Double, code: String, showsPositiveSign: Bool = true) -> String {
        guard showsPositiveSign else { return money(value, code, keepsSign: true) }
        return value < 0 ? "+\(money(value, code))" : money(value, code)
    }

    /// 朗读版。单笔借入/回款按存储档位说方向，不朗读视觉正号。
    static func spoken(_ value: Double, code: String, lang: String = AppLanguage.current,
                       entryKind: String? = nil) -> String {
        let core = money(value, code)
        guard value < 0 else { return core }
        // DesignSystem 也由 widget 共编，那里没有 LedgerEntryKind；这里只读稳定 rawValue，
        // 不参与计入支出、写入或档位投影。单测用真实枚举 rawValue 核对这份桥接。
        switch entryKind?.trimmingCharacters(in: .whitespacesAndNewlines) {
        case "loanOut": return L("借入 \(core)", "Borrowed \(core)", lang)
        case "loanRepay", "reimbursable": return L("回款 \(core)", "Money received \(core)", lang)
        default: return L("退款 \(core)", "Refund \(core)", lang)
        }
    }

    /// 绝对值 → 屏幕上那串钱。**全 App 唯一的「Double → 金额串」出口**（它与 `MoneyFormatter`
    /// 是同一支：本函数只负责「绝对值 / 保号」那一格，串由 `MoneyFormatter.string` 造）。
    ///
    /// ⚠️⚠️ **先 `MoneyRounding.round` 再格式化**，这一句不是多余的：
    /// Foundation 的 `.currency` 默认取整是**银行家舍入**（half-even），而全 App
    /// 其余每一处金额算术（`MoneyRounding.round`：概览卡分量、日段头合计、行内折算值）
    /// 用的是 `.toNearestOrAwayFromZero`。两套取整在**半个最小单位**上分道扬镳：
    /// 一笔 £12.125 原来在账单行印「£12,12」、在它正上方的日期段头印「£12,13」——
    /// 同一笔钱、同一屏、两串不同的字（宪章⑨）。£0.005 更糟：行印「£0,00」（一行
    /// 「等于零」的账），段头印「£0,01」。
    /// 可达性不是理论上的：手动记账表单对小数位零约束（`AddTransactionFormView`
    /// 只校验 `Double(...)` + `> 0`，`.decimalPad` 打得出三位小数），
    /// 导入的备份 JSON 是任意 Double，3 位小数币种（BHD/KWD）门槛更低。
    /// ⛔ 别把这一句挪到调用点去「按需加」——它必须是这个函数的第一件事，
    /// 否则下一个金额显示点又会各带一套取整。
    /// 钉在 `financeTests/AdversarialDataTests` 的 `dayHeaderAndRowMustRenderTheSameString`
    /// / `dayHeaderEqualsSumOfRenderedRows` / `subMinorUnitAmountIsStorable` 三条上。
    /// money-blur: 只造串（`SignedAmountText` 的私有格式化器）。视图那一半在
    /// `SignedAmountText.body` 上挂着 `.moneyBlur()`，⛔ 别在这里再挂一次。
    ///
    /// ⭐ **2026-09-03 验收轮 1 起走 `MoneyFormatter.string`**（真减号 U+2212 / 窄空格 U+202F
    /// 两条护栏由它给，于是账单行 / 日分段头 / 眉题右值 / 锚点块附注一次全部跟上）。
    /// 取整仍是**第一件事** —— `MoneyFormatter.string` 自己先 `MoneyRounding.round`，
    /// 这里不再重复取整（取两次是幂等的，但两处各写一遍就是两个会各自漂移的口径）。
    /// `keepsSign` = 把负号交给格式化器自己印（`−£42.28`，U+2212）。`MoneyRounding.round`
    /// 走的是 `.toNearestOrAwayFromZero`，对负数与正数对称（−12.125 → −12.13），
    /// 所以两条路印出来的绝对值逐位相同。
    private static func money(_ value: Double, _ code: String, keepsSign: Bool = false) -> String {
        MoneyFormatter.string(keepsSign ? value : abs(value), code: code)
    }
}

/// 分类名的显示写法。见文件头：原 `CategoryChip` 视图的静态那一半。
enum CategoryChip {

    /// 「未分类」的库内哨兵值（原 `CategoryStyle.uncategorizedName`，值逐字相同）。
    static let uncategorizedName = "Uncategorized"

    /// 分类名的**显示写法**：哨兵值 `"Uncategorized"` → 「未分类 / Uncategorized」，其余原样。
    ///
    /// 提成静态纯函数是因为它有**很多**调用点，而它们大多不是胶囊（写这句时是三个：这颗胶囊本身、
    /// 账单行的 VoiceOver hint（`TransactionRowView.accessibilityDetail`）、
    /// 以及详情页那行普通文字（`TransactionDetailView.detailSection`——那里刻意**不**用胶囊，
    /// 见下面 `CategoryPickerStrip` 的注释）；2026-09-28 已经是十几处，散在账单 / 日历 / 详情 /
    /// 税务标记 / 助手 / 计数卡 / 快捷指令回执里 —— ⛔ 别再把个数写进碑，`grep -rn "CategoryChip.displayName"` 拿实数）。
    /// 各写一份 `text == "Uncategorized"` 的话，改哨兵值时必然漏掉一处，
    /// 而漏掉的那处会当着用户的面把内部哨兵值印出来。
    /// ⛔ 只管**显示**，绝不参与存储或比较：库里那一列永远是 `"Uncategorized"`。
    static func displayName(_ text: String, lang: String = AppLanguage.current) -> String {
        text == uncategorizedName ? L("未分类", "Uncategorized", lang) : text
    }
}
