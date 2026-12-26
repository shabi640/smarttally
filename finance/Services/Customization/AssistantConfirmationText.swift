import Foundation

/// 每次 L 只含一个计数，让四语分别选单复数；组合后仍是一颗 Text。
enum AssistantConfirmationText {
    static func partialRestore(recorded: Int, found: Int, lang: String) -> String {
        let before = L("当时记了 \(recorded) 笔。",
                       recorded == 1 ? "1 entry was recorded." : "\(recorded) entries were recorded.", lang)
        let now = L("现在还找得回 \(found) 笔。",
                    found == 1 ? "1 entry can still be found." : "\(found) entries can still be found.", lang)
        return [before, now, L("其余的已经被删掉或又改过了。",
                              "The rest were deleted or changed again since.", lang)].joined(separator: " ")
    }

    static func categoryRename(entries: Int, rules: Int, templates: Int, lang: String) -> String {
        let entryText = L("会改写 \(entries) 笔账。",
                          entries == 1 ? "1 entry will be rewritten." : "\(entries) entries will be rewritten.", lang)
        let ruleText = L("会改写 \(rules) 条规则。",
                         rules == 1 ? "1 rule will be rewritten." : "\(rules) rules will be rewritten.", lang)
        let templateText = L("会改写 \(templates) 个周期账。",
                             templates == 1 ? "1 recurring bill will be rewritten." : "\(templates) recurring bills will be rewritten.", lang)
        return [entryText, ruleText, templateText].joined(separator: " ")
    }

    /// 批量确认卡上「涉及：A、B、C」那一行（`SmartSettingsView.bulkMerchantLine`）。⚠️ 只有**多于一家**时才印，否则 nil。
    ///
    /// ⭐ 分隔符跟语言走（B077 N-AA12-b；aa-closing-r3 2026-10-15 起草、round2 · aa-remnants 2026-10-21 落地）：
    ///   中文顿号「、」，其余五语「, 」—— 走全仓既有那条 key `L("、", ", ", lang)`（`AASplitDebtCopy` /
    ///   `CapabilityRegistry` / `CategoryRulesView` 等十处同一句，四语译文早就是「, 」），零新 key。
    ///   改前写死顿号：en / de / fr / es / pt 的批量卡上印「Shops: U77Dinner、U77Ben、U77Ana」
    ///   （aa-closing-r2 s6 实拍，`docs/validation/release-followup-2026-10-11/aa-closing-r2/shots/contact-sheets/*-s6-bulk.png`）。
    /// ⚠️ ⛔ 没走 `ListFormatter`：它会在最后一项前插连词（「A, B and C」），而「还有 N 家」那一档的句子
    ///   自己带着连词（「…, and 2 more」/「… und 2 weitere」）—— 两个连词叠在一句里。名单只是点名，⛔ 不是一句话。
    static func bulkMerchants(_ merchants: [String], overflow: Int, lang: String) -> String? {
        guard merchants.count > 1 else { return nil }
        let names = merchants.joined(separator: L("、", ", ", lang))
        if overflow > 0 {
            return L("涉及：\(names)，还有 \(overflow) 家", "Shops: \(names), and \(overflow) more", lang)
        }
        return L("涉及：\(names)", "Shops: \(names)", lang)
    }

    static func categoryDelete(entries: Int, rules: Int, lang: String) -> String {
        let entryText = L("会把 \(entries) 笔账变成未分类。",
                          entries == 1 ? "1 entry will become uncategorised." : "\(entries) entries will become uncategorised.", lang)
        let ruleText = L("会删掉 \(rules) 条规则。",
                         rules == 1 ? "1 rule will be removed." : "\(rules) rules will be removed.", lang)
        return [entryText, ruleText].joined(separator: " ")
    }
}
