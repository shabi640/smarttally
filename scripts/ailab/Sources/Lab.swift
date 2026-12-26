//
//  Lab.swift — 全台共用的常量、归一化、渲染
//
//  ⚠️ 这个文件里的每一条都是**判据的一部分**：改 `sanitize`、改 `normalizeAmount`，
//  golden 都会整片变红。那不是坏事（那说明门在工作），但改之前先想清楚要不要连带
//  重录全部 golden。
//
//  ⭐ 生成参数（temperature / maximumResponseTokens）**不在这里** ——
//  它们是生产常量 `AssistantModelOptions`（`finance/Services/AssistantRouter.swift`），
//  由 run.sh 源级编译进来。评测台再定义一份就是「一个判据两个副本」。
//

import Foundation
import FoundationModels

enum Lab {

    /// 错误 → **稳定短标签**。⛔ 别把 `String(describing:)` 直接写进 golden：
    /// 那串东西带着框架内部的类型路径与 debugDescription，换一版 SDK 就整片假红，
    /// 而门要盯的是「行为变了没有」，不是「错误描述文案变了没有」。
    ///
    /// ⭐ 2026-10-19（B059 · U51）：**直接转调生产的 `AssistantRouter.errorTag`**，评测台不再自己写一张表。
    /// 改前这里只认旧错误族 `LanguageModelSession.GenerationError` 的 9 档，没有 macOS 27 那一支 ——
    /// iOS/macOS 27 SDK 链接的二进制在 27 运行时抛的是 `LanguageModelError` / `LanguageModelSession.Error` /
    /// `SystemLanguageModel.Error` 新三族，落进兜底只剩一串 `String(describing:)`。生产侧那份（U58 已做，
    /// 读者 `FMErrorMappingTests`）两代都认，而 `AssistantRouter.swift` 本来就在 run.sh 的 `PRODUCTION_SOURCES` 里 ——
    /// ⇒ 「与生产同一张表」只留一份副本，漂移在结构上不可能发生（同 R-C 换源的理由）。
    /// ⛔ 别改成转调 `FMErrorMapping`（那个文件要 App 的话术层，不在评测台的编译单元里）。
    /// ⚠️ 改这里不动 golden 字节：2026-10-19 核过 10 份 golden 的 `ERROR` / `SCHEMA-FAILED` / `ERR:` 行都是 0。
    /// ⚠️ `financeTests/CoreTierEvaluationTests.swift` 的 `CoreEvalRender.errorTag` 同日改成同一句转调（那份是本函数的逐字副本）。
    static func errorTag(_ error: Error) -> String {
        AssistantRouter.errorTag(error)
    }

    /// nil 在 golden 里的写法。刻意用一个**不可能出现在模型输出里**的记号，
    /// 免得「模型真的答了 nil 这三个字母」和「字段缺席」在 diff 上长得一样。
    static let nilMark = "·"

    /// 把任意模型输出压成 golden 能逐字节比的一行：去掉换行/控制符、压缩空白、截断。
    static func sanitize(_ s: String, limit: Int = 200) -> String {
        var out = ""
        var lastWasSpace = false
        for ch in s.unicodeScalars {
            let isSpace = CharacterSet.whitespacesAndNewlines.contains(ch)
                || CharacterSet.controlCharacters.contains(ch)
            if isSpace {
                if !lastWasSpace { out.unicodeScalars.append(" ") }
                lastWasSpace = true
            } else {
                out.unicodeScalars.append(ch)
                lastWasSpace = false
            }
        }
        out = out.trimmingCharacters(in: .whitespaces)
        if out.count > limit { out = String(out.prefix(limit)) + "…<truncated>" }
        return out.isEmpty ? "<empty>" : out
    }

    /// 金额判分用的归一化：`2000` / `2000.0` / `2,000` / `￥2000` 视为同一个数。
    /// ⚠️ 只用于**判分**，不用于 golden 渲染 —— golden 记的是模型的原样输出。
    static func normalizeAmount(_ s: String?) -> String? {
        guard let s else { return nil }
        let filtered = s.filter { $0.isNumber || $0 == "." || $0 == "-" }
        guard let d = Double(filtered), d.isFinite else { return nil }
        return d == d.rounded() ? String(Int(d)) : String(format: "%.2f", d)
    }

    /// 期望值与实测值是否算命中。**数值型的格**走归一化，其余逐字比。
    ///
    /// ⚠️ 数值那支**不能**写成 `normalizeAmount(expected) == normalizeAmount(actual)`：
    /// `normalizeAmount("EUR")` 也返回 nil，于是「期望 nil、实测被灌进一个非数字」会被判成命中 ——
    /// 而那恰恰是 R-A P3 抓到的真实失败形态（自由 String 字段被灌 `EUR`）。
    /// 判分器**不能对它要抓的那类错误免疫**，所以非数字一律不命中。
    static func matches(field: String, expected: String?, actual: String?) -> Bool {
        let a = actual?.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedActual = (a?.isEmpty ?? true) ? nil : a
        if numericFields.contains(field) {
            let want = normalizeAmount(expected)
            guard let raw = normalizedActual else { return want == nil }
            guard let got = normalizeAmount(raw) else { return false }  // 非数字：永不命中
            return want == got
        }
        return expected == normalizedActual
    }

    /// ⭐⭐ **集合型那一格的比对**（2026-09-02 波 5 收账批）。
    ///
    /// ⚠️ **顺序敏感**：`AssistantDeltaSchema.decodeLists` 保的就是模型给的顺序，
    /// 而落库那一侧（`TallySelection.countedCategories` 的 foldKey 首见为准）
    /// 同样按首次出现 —— 顺序在这条链路上是有意义的，⛔ 别当集合比。
    /// ⚠️ 逐项 trim；空名单与「没写」是同一档（`nil`）—— 与单值那一份一致。
    static func matchesList(field: String, expected: [String]?, actual: [String]?) -> Bool {
        func clean(_ xs: [String]?) -> [String]? {
            let out = (xs ?? []).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            return out.isEmpty ? nil : out
        }
        return clean(expected) == clean(actual)
    }

    /// 「值是个数」的那几格（`CapabilityField` 的 rawValue）。
    /// ⚠️ 与 `AssistantDeltaExtractor.shape(for:)` 里判成 `.free` 的数值格是同一批 ——
    /// 它们没有 anyOf 兜着，就是 R-A 说的那个「漏斗口」。
    static let numericFields: Set<String> = ["budgetAmount", "amount"]

    /// `12/17 (70.6%)` 这种比分固定形状，免得位数变化把无关行也推得对不齐。
    static func score(_ hit: Int, _ total: Int) -> String {
        let pct = total == 0 ? 0.0 : (Double(hit) * 100.0 / Double(total))
        return "\(hit)/\(total) (\(String(format: "%.1f", pct))%)"
    }

    /// 定宽左对齐（按 Character 数，中文按 1 计 —— golden 是给 diff 看的，不是给排版看的）
    static func pad(_ s: String, _ width: Int) -> String {
        s.count >= width ? s : s + String(repeating: " ", count: width - s.count)
    }

    // MARK: - 分语言（R-Q）

    /// 汇总时的**固定语言序**。⛔ 别用字典遍历 —— golden 是逐字节比的，
    /// 而字典遍历顺序不确定 ⇒ 每次跑都可能假红。
    static let languageOrder = ["zh", "en", "fr", "de", "es", "pt"]

    /// 这一条语料是哪门语言。
    ///
    /// ⭐⭐ **判据分两档，这是本轮最容易读错的一处**：
    /// · 语料自己写了 `lang` ⇒ 以它为准（fr/de/es/pt 的 case **必须**自己写）；
    /// · 没写 ⇒ 按字符猜，而**只猜得出中英两档** —— 靠的是「中文有 CJK 码点」
    ///   这个巧合（与 `AssistantLexiconL10n` 文件头那段碑逐字同一条理由）。
    /// ⇒ R-Q 之前的 ~400 条老语料一个字都不用改，而它们本来就只有中英两档。
    /// ⛔ 别指望这个函数能认出法语和西班牙语：`budget` 是 fr 也是 en，
    ///    `gasto` 是 es 也是 pt —— 语言在字符层面反推不出来。
    static func language(declared: String?, text: String) -> String {
        if let declared, !declared.isEmpty { return declared }
        return text.unicodeScalars.contains { $0.value > 0x2E80 } ? "zh" : "en"
    }

    /// 一门语言的计数。
    struct LangTally {
        var hit = 0
        var total = 0
        /// 域外句（`verb == outOfScope`）：总数与被正确拒绝的数。
        var oosTotal = 0
        var oosRejected = 0
        /// 域内句被误拒的数（**这一格比总正确率重要**，碑在 P5）。
        var falseReject = 0
        var inDomainTotal = 0
    }

    /// 分语言汇总行（⚠️ 只印**语料里真的出现过**的语言 —— 印一行 `0/0` 只会
    /// 让人以为那门语言测过了）。
    static func languageRows(_ tally: [String: LangTally], indent: String = "  ") -> [String] {
        var out: [String] = []
        for lang in languageOrder {
            guard let t = tally[lang], t.total > 0 else { continue }
            out.append("\(indent)\(pad(lang, 4)): \(score(t.hit, t.total))")
        }
        return out
    }
}

// MARK: - 一次 delta 抽取的结果

/// 一条能力的 delta。**字段集来自生产代码**（`AssistantDeltaSchema.fieldPlans`），
/// ⛔ 评测台不再自己声明一套字段 —— 那正是 R-A 留下的「复刻品」债。
struct LabDelta {
    /// 字段名 → 模型给的原样串。缺席 = 没填。
    var values: [String: String] = [:]
    /// ⭐⭐ **集合型那一格**（2026-09-02 波 5 收账批）：字段名 → 模型给的那份名单。
    /// ⚠️ 它与 `values` 是**两张表**，理由逐字照生产侧 `CapabilityInput`：
    /// 把一份名单拼成一个串塞回单值那张，`filledCount` / 多轮追问就会把一份名单
    /// 当成一个值。⛔ 别合并。
    var lists: [String: [String]] = [:]
    /// 字段顺序（渲染用），来自 fieldPlans。
    var order: [String] = []

    /// ⚠️ 集合型那一格**算一格**（非空名单 = 填了）—— ⛔ 别按名单长度累加。
    var filledCount: Int {
        order.filter { values[$0] != nil || !(lists[$0]?.isEmpty ?? true) }.count
    }

    /// golden 里的一行。原样记录模型输出（只过 sanitize），不做业务归一化。
    /// ⚠️ 集合型那一格渲成 `名单|用竖线连起来`（**保序**，⛔ 不排序：
    /// golden 是逐字节比的，而顺序本身就是这一格的一部分）。
    var canonical: String {
        order.map { name -> String in
            if let list = lists[name], !list.isEmpty {
                return "\(LabDelta.short(name))=\(Lab.sanitize(list.joined(separator: "|"), limit: 40))"
            }
            guard let v = values[name], !v.trimmingCharacters(in: .whitespaces).isEmpty else {
                return "\(LabDelta.short(name))=\(Lab.nilMark)"
            }
            return "\(LabDelta.short(name))=\(Lab.sanitize(v, limit: 40))"
        }.joined(separator: " ")
    }

    /// 字段短名 —— golden 一行放得下。⚠️ 是**渲染**用的别名，不是判据。
    static func short(_ name: String) -> String {
        switch name {
        case "budgetAmount":    return "budget"
        case "monthPeriodDay":  return "day"
        case "homeCurrency":    return "cur"
        case "appLanguage":     return "lang"
        case "graceSeconds":    return "grace"
        case "newCategoryName": return "newCat"
        case "categoryName":    return "cat"
        case "ruleKeyword":     return "rule"
        case "nextDueDate":     return "due"
        default:                return name
        }
    }
}
