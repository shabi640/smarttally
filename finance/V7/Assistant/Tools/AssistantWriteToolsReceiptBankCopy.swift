//
//  AssistantWriteToolsReceiptBankCopy.swift
//  finance · v7 AI 接口批 · 第四轮 W11：`propose_receipt_edit` 放开钱庄三档（进账 / 单条还款 / 金库存取）之后卡上与回给模型的字
//
//  版式照 74（改）/ 75（删）套，不另画（UI-SPEC §3.23；W11 设计页 §3）。中文在前、英文直引号。给模型的一句（`message`）不带内部类型名。
//  14 页 47 单子上的欠条 / 目标那一行也用这里的 `iouLine` / `goalLine`（两处一句话）。
//

import Foundation

extension AssistantWriteToolsReceiptCopy {

    /// 中文句子里名字后面接中文字时要不要空一格（W11 跟进，总控 11-15）：名字以拉丁字母或数字结尾 ⇒ 空一格（「Sam 还的」）；
    /// 以中日韩文字（或别的）结尾 ⇒ 不空（「同事还的」）。只给中文句子用，英文句子不变。
    static func zhName(_ name: String) -> String {
        guard let last = name.unicodeScalars.last else { return name }
        // 字母或数字、又不是中日韩文字（汉字、假名、谚文在 alphanumerics 里，先排除）⇒ 拉丁一类。
        let latinOrDigit = !isCJK(last) && CharacterSet.alphanumerics.contains(last)
        return latinOrDigit ? name + " " : name
    }

    private static func isCJK(_ s: Unicode.Scalar) -> Bool {
        switch s.value {
        case 0x3040...0x30FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0xAC00...0xD7AF, 0x20000...0x2FA1F: return true
        default: return false
        }
    }

    // MARK: - 给模型的一句（出错时）

    /// 1.0 的储值卡充值（v7 不再产生）：这一版不在这里改。
    static func topUpRowUnsupported(_ lang: String) -> String {
        L("这一笔是储值卡充值，这一版不在这里改。", "This is a stored-card top-up; this version can't change it here.", lang)
    }
    /// 还款改大到比欠条欠的多（RULINGS H5-108 ②：哪条路都不许写出「还的比欠的多」）。
    static func repaymentOver(who: String, most: String, asked: String, _ lang: String) -> String {
        L("这一笔最多改成 \(most)，改成 \(asked) 就比\(who)欠的多了。多出来的是什么钱，先问用户。",
          "This repayment can go up to \(most); \(asked) is more than \(who) owes. Ask the user what the extra is first.", lang)
    }
    /// 还款没挂上任何欠条、照样比欠的多（`repaymentMax` 算不出上限时的退路）。
    static func repaymentOverPlain(_ lang: String) -> String {
        L("改完就比欠条欠的多了。多出来的是什么钱，先问用户。", "That would be more than the IOU is owed. Ask the user what the extra is first.", lang)
    }
    /// 金库改 / 删完目标里的钱变负（RULINGS H5-108：不许写出「目标里的钱是负数」）。
    static func vaultBelowZero(goal: String, after: String, _ lang: String) -> String {
        L("改完「\(goal)」只剩 \(after)：取出来的比存进去的多了。", "\"\(goal)\" would be left at \(after): more taken out than put in.", lang)
    }

    // MARK: - 标题

    /// 钱庄这三档在标题里叫什么：进账「转账 · 妈妈」、还款「还小王的」/「Sam 还的」、存取「存 · 日本机票」/「取 · 应急」。
    static func bankSubject(_ tx: Transaction, goalName: String?, _ lang: String) -> String {
        let who = tx.merchant.trimmingCharacters(in: .whitespacesAndNewlines)
        switch tx.kind {
        case .income?:
            let source = BankCopy.sourceTitle(IncomeSource(rawValue: tx.category) ?? .otherIncome, lang: lang)
            return who.isEmpty ? source : "\(source) · \(who)"
        case .loanRepay?:
            return tx.amount < 0 ? L("\(zhName(who))还的", "From \(who)", lang) : L("还\(who)的", "To \(who)", lang)
        case .savingsDeposit?:
            return BankCopy.vaultRow(goalName: goalName ?? who, amount: tx.amount, note: nil, autoSave: false, autoSaveAmount: nil,
                                     currency: tx.currencyCode, lang: lang).n
        default:
            return who
        }
    }
    /// 一次改了几样：「改进账 · …」「改还款 · …」「改存取 · …」。
    static func bankEditTitle(_ tx: Transaction, subject: String, _ lang: String) -> String {
        switch tx.kind {
        case .income?: return L("改进账 · \(subject)", "Edit income · \(subject)", lang)
        case .loanRepay?: return L("改还款 · \(subject)", "Edit repayment · \(subject)", lang)
        default: return L("改存取 · \(subject)", "Edit vault move · \(subject)", lang)
        }
    }
    static func bankDeleteTitle(_ tx: Transaction, _ lang: String) -> String {
        switch tx.kind {
        case .income?: return L("删掉这笔进账", "Delete this income", lang)
        case .loanRepay?: return L("删掉这笔还款", "Delete this repayment", lang)
        default: return L("删掉这笔存取", "Delete this vault move", lang)
        }
    }

    // MARK: - 后果行

    static func iouLabel(_ lang: String) -> String { L("欠条", "IOU", lang) }
    static func incomeMonthLabel(_ lang: String) -> String { L("本月进账", "This month's income", lang) }
    static func receivedMonthLabel(_ lang: String) -> String { L("本月收回", "Received this month", lang) }
    static func repaidMonthLabel(_ lang: String) -> String { L("本月还了", "Repaid this month", lang) }
    static func savedMonthLabel(_ lang: String) -> String { L("本月存了", "Saved this month", lang) }
    static func takenMonthLabel(_ lang: String) -> String { L("本月取了", "Taken out this month", lang) }
    static func vaultTotalLabel(_ lang: String) -> String { L("金库一共", "Vault total", lang) }
    static func fixedIncomeLabel(_ lang: String) -> String { L("固定进账", "Fixed income", lang) }

    /// 「Sam 欠我 £24.00 · 还剩 £0.00 → £24.00」/「我欠小王 £500.00 · 还剩 £300.00 → £350.00」。
    static func iouLine(_ e: IOUEngine.RowEffect, _ lang: String) -> String {
        let c = e.currency
        let whole = STMoney.exact(e.original, c)
        let head = e.direction == .owedToMe ? L("\(zhName(e.who))欠我 \(whole)", "\(e.who) owes me \(whole)", lang)
                                            : L("我欠\(e.who) \(whole)", "I owe \(e.who) \(whole)", lang)
        return L("\(head) · 还剩 \(STMoney.exact(e.leftBefore, c)) → \(STMoney.exact(e.leftAfter, c))",
                 "\(head) · left \(STMoney.exact(e.leftBefore, c)) → \(STMoney.exact(e.leftAfter, c))", lang)
    }
    /// 目标那一行：「日本机票 · £800 → £700 / £1,200」；目标删了：「金库 · 目标已经删了 · 钱照样算在金库里」。
    static func goalLine(_ e: VaultEngine.RowEffect, _ lang: String) -> (k: String, v: String) {
        guard let name = e.goalName, let target = e.target else {
            return (vaultTotalLabel(lang), L("目标已经删了 · 钱照样算在金库里", "Goal deleted · the money still counts in the vault", lang))
        }
        let c = e.currency
        return (name, "\(STMoney.whole(e.haveBefore, c)) → \(STMoney.whole(e.haveAfter, c)) / \(STMoney.whole(target, c))")
    }
    /// 「£3,404.20 → £3,454.20」，「· 2 张」只在删的时候带。
    static func totalChange(_ from: String, _ to: String, count: Int?, _ lang: String) -> String {
        guard let count else { return "\(from) → \(to)" }
        return L("\(from) → \(to) · \(count) 张", "\(from) → \(to) · \(count) \(count == 1 ? "entry" : "entries")", lang)
    }
    /// 删一张固定进账打出来的进账：「不动 · 下一张 12.20 照常」。
    static func fixedIncomeStays(next: String, _ lang: String) -> String {
        L("不动 · 下一张 \(next) 照常", "unchanged · next on \(next) as usual", lang)
    }

    // MARK: - 橙线

    /// ④ A 工资删了：「这笔工资当时自动存了 £300.00 → 日本机票：这里只删进账，金库里那一笔留着；要连自动存一起退回去，撤销那条进账回执。」
    /// 自动存进了几个目标（`count`）：一个说「那一笔」，几个说「那几笔」。
    static func salaryDeleteKeepsAutoSave(_ saved: String, goals: String, count: Int = 1, _ lang: String) -> String {
        let those = count > 1 ? "那几笔" : "那一笔"
        return L("这笔工资当时自动存了 \(saved) → \(goals)：这里只删进账，金库里\(those)留着；要连自动存一起退回去，撤销那条进账回执。",
                 "This salary auto-saved \(saved) to \(goals) at the time: only the income is deleted and the vault keeps that money; to take both back, undo that income's history item.", lang)
    }
    /// 改工资的金额：「这笔工资当时自动存了 £300.00 → 日本机票：金额改了，那一笔不跟着变。」
    static func salaryEditKeepsAutoSave(_ saved: String, goals: String, _ lang: String) -> String {
        L("这笔工资当时自动存了 \(saved) → \(goals)：金额改了，那一笔不跟着变。",
          "This salary auto-saved \(saved) to \(goals) at the time: changing the amount doesn't change that.", lang)
    }
    /// 固定进账打出来的那一张，改：「只改这一张；以后每月的数在固定账单里改。」
    static func fixedIncomeOnlyThisOne(_ lang: String) -> String {
        L("只改这一张；以后每月的数在固定账单里改。", "Only this one changes; future months are set in fixed bills.", lang)
    }
    /// ② A：「Sam 那张原来已经还清：改完还欠 £4.00，重新挂回「别人欠我」。」/ 删：「…删了这一笔就重新挂回「别人欠我」。」
    static func iouReopens(_ e: IOUEngine.RowEffect, delete: Bool, _ lang: String) -> String {
        let list = e.direction == .owedToMe ? L("别人欠我", "Owed to me", lang) : L("我欠别人", "I owe", lang)
        if delete {
            return L("\(zhName(e.who))那张原来已经还清：删了这一笔就重新挂回「\(list)」。",
                     "\(e.who)'s IOU was settled: deleting this puts it back under \"\(list)\".", lang)
        }
        let left = STMoney.exact(e.leftAfter, e.currency)
        return L("\(zhName(e.who))那张原来已经还清：改完还欠 \(left)，重新挂回「\(list)」。",
                 "\(e.who)'s IOU was settled: after this \(left) is still owed, so it goes back under \"\(list)\".", lang)
    }
    /// 先借先还分在几张欠条上：「这笔按先借先还分在 2 张欠条上，几张一起变。」
    static func iouSplitAcross(_ n: Int, _ lang: String) -> String {
        L("这笔按先借先还分在 \(n) 张欠条上，几张一起变。", "This repayment is spread over \(n) IOUs, oldest first; they all change.", lang)
    }
    /// 发工资后自动存的那一张：「这一笔是发工资后自动存的：只改这一笔，以后每月存多少在目标里改。」
    static func autoSaveRowOnlyThisOne(_ lang: String) -> String {
        L("这一笔是发工资后自动存的：只改这一笔，以后每月存多少在目标里改。",
          "This was saved automatically after payday: only this one changes; the monthly amount is set on the goal.", lang)
    }
    /// ③ A：「日本机票原来已经存到了：改完还差 £100.00，摘掉「存到了」，发工资后接着自动存。」
    static func goalUnmarked(_ e: VaultEngine.RowEffect, _ lang: String) -> String {
        let name = e.goalName ?? ""
        let short = STMoney.exact(max(0, (e.target ?? 0) - e.haveAfter), e.currency)
        return L("\(zhName(name))原来已经存到了：改完还差 \(short)，摘掉「存到了」，发工资后接着自动存。",
                 "\(name) was reached: after this it's \(short) short, so \"Reached\" comes off and payday auto-save resumes.", lang)
    }
}
