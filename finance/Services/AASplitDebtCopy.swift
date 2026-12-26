import Foundation

struct AASplitFollowValues: Equatable {
    let date: Date
    let currency: String
}

enum AASplitDebtCopy {
    static func deleting(_ rows: [Transaction], lang: String) -> String {
        guard !rows.isEmpty else { return "" }
        let names = rows.prefix(4).map {
            $0.merchant + pairSeparator(after: $0.merchant) + SignedAmountText.string($0.amount, code: $0.currencyCode)
        }.joined(separator: L("、", ", ", lang))
        let list = rows.count > 4
            ? L("\(names) 等 \(rows.count) 笔", "\(names), \(rows.count) IOUs in total", lang) : names
        return L("也会删除未结清的欠账：\(list)。", "Also delete the unsettled IOUs: \(list).", lang)
    }

    /// 点名里「名字 金额」中间那个空格（2026-10-14 B077 实拍）。
    /// · 名字以拉丁 / 西里尔等字母收尾 ⇒ **不换行空格** U+00A0：改前普通空格在 402 / 440 上把「Ana ⏎ £20,00」
    ///   「Dan ⏎ £20,00」拆在两行（英 / 葡 / 中都有），读起来像两件事；分隔符（逗号 / 顿号）那一侧照旧可以折。
    /// · 名字以汉字 / 假名 / 谚文收尾 ⇒ **普通空格**：CJK 任意两字之间都能断行，不换行空格只会把断点挤进名字中间
    ///   （实拍「其他 ⏎ 人 £10,00」）—— 那一档宁可在名字与金额之间折。⚠️ 这只多给了一个断点、⛔ 不保证名字不拆：
    ///   行满时汉字名字本身照中文排版惯例仍会在字间折（AX5 · 402 实拍「其 ⏎ 他人 £10,00。」）。
    static func pairSeparator(after name: String) -> String {
        guard let last = name.unicodeScalars.last else { return "\u{00A0}" }
        let value = last.value
        let isCJK = last.properties.isIdeographic
            || (0x3040...0x30FF).contains(value)   // 平假名 / 片假名
            || (0xAC00...0xD7AF).contains(value)   // 谚文音节
        return isCJK ? " " : "\u{00A0}"
    }
}
