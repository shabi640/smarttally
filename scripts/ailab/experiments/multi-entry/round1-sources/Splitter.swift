//
//  Splitter.swift —— 主臂 A 的**纯代码切分器原型**（⚠️ 探针代码，不是生产代码）
//
//  设计的那一条主心骨：**金额 token 是锚**。
//   · 句子里有几个金额 token，就有几笔；
//   · 切点只可能落在**两个相邻金额之间**的那段文字里。
//  ⭐ 这条直接买下两件事：
//   ① **单笔句结构上不可能被误切**（只有一个金额 ⇒ 没有「两个金额之间」）——
//      「Marks and Spencer 20」「Fish & Chips 8」里的 and / & 落在第一个金额之前，
//      连候选切点都不是；
//   ② 商户名里的连接词只有在**两个金额中间**时才可能骗到切分器。
//
//  三条选点规则（按序）：
//   R1 —— 紧跟在前一个金额后面的那个连接词（中间只许有空白或一个钱的说法「32 欧元 和…」）。
//         这是「M1 A1 连 M2 A2」那种最常见的语序。
//   R2 —— 退而求其次：两金额之间**最后**一个连接词。
//         这是「spent 20 at Tesco and 15 at Costa」那种金额前置语序，而它顺带
//         接住了「spent 20 at Marks and Spencer and 8 at Costa」——「最后一个」
//         恰好是真正的连接词，店名里那个在前面。
//   R3 —— 一个连接词都没有：在前一个金额的**紧后面**零宽切开（「星巴克32打车45」）。
//
//  ⚠️ 歧义档（各 / 一共 / 区间）是**这个原型自己加的三条闸**，生产代码里没有。
//     它们的存在本身是探针的一个产出：不加这三条，那几句会静默变成错的笔数。
//

import Foundation

enum MultiSplit {

    // MARK: - 1. 金额 token 的位置

    /// 一个金额 token 与它在句子里的位置（UTF-16）。
    struct AmountHit {
        let token: String
        let range: NSRange
    }

    /// ⚠️ 这段循环是 `LedgerSentenceRules.amountTokens` 的**位置版复刻**（生产那份只返回串）。
    /// 判据表全部取生产常量（`nonMoneySuffixes` / `nonMoneyPrefixes` / `maxAmount` /
    /// `AmountFieldText.parse`），所以漂移只可能出现在循环本身 —— 而
    /// `verifyAgainstProduction` 会把它当场打红。
    static func amountHits(in text: String) -> [AmountHit] {
        let pattern = #"\d[\d.,]*\d|\d"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = text as NSString
        var out: [AmountHit] = []
        for m in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let raw = ns.substring(with: m.range)
            let start = m.range.location
            let end = start + m.range.length

            let before = start > 0 ? ns.substring(with: NSRange(location: start - 1, length: 1)) : ""
            let after = end < ns.length ? ns.substring(with: NSRange(location: end, length: 1)) : ""
            if "/-:".contains(before) || "/-:".contains(after) { continue }

            let tail = ns.substring(from: end).trimmingCharacters(in: .whitespaces).lowercased()
            if LedgerSentenceRules.nonMoneySuffixes.contains(where: { tail.hasPrefix($0) }) { continue }
            let head = ns.substring(to: start).trimmingCharacters(in: .whitespaces).lowercased()
            if LedgerSentenceRules.nonMoneyPrefixes.contains(where: { head.hasSuffix($0) }) { continue }

            guard let value = AmountFieldText.parse(raw), value.isFinite,
                  value > 0, value <= LedgerSentenceRules.maxAmount else { continue }
            out.append(AmountHit(token: raw, range: m.range))
        }
        return out
    }

    /// 复刻与生产是否逐条一致。不一致返回一句话说明（调用方当场打红）。
    static func verifyAgainstProduction(_ text: String, _ hits: [AmountHit]) -> String? {
        let production = LedgerSentenceRules.amountTokens(in: text)
        let mine = hits.map(\.token)
        guard production == mine else {
            return "AMOUNT-SCAN-DRIFT production=\(production) probe=\(mine)"
        }
        return nil
    }

    // MARK: - 2. 连接词表（六语）

    /// 中日韩：**按子串**（词间没有空格，词边界无从谈起）。⚠️ 长的排前面。
    static let cjkConnectors: [String] = [
        "再加上", "还有", "以及", "另外", "加上", "外加",
        "和", "跟", "与", "及",
        "、", "，", "；", "。",
    ]

    /// 拉丁：**按整词**（两侧不许是字母/数字）。
    /// ⚠️ 单字母的 `y`(es) / `e`(pt) 必须过词边界 —— 否则 `Pingo Doce` 里的 e 就是个切点。
    static let latinWordConnectors: [String] = [
        "and", "plus", "then", "also",   // en
        "et",                            // fr
        "und",                           // de
        "y",                             // es
        "e",                             // pt
    ]

    /// 记号：不需要词边界。
    static let symbolConnectors: [String] = ["&", "+", ",", ";"]

    /// 「32 **欧元** 和…」里那个可以跨过去的尾巴。取的是生产的币种说法表 ∪ 几个量词式说法。
    /// ⚠️ 「块 / 元」刻意**不进** `currencyMentions`（生产的裁定：那是量词不是币种），
    ///    但作为「可以跨过去的尾巴」它们是安全的 —— 这里只用来判「切点前面这段是不是钱的尾巴」。
    static let moneyTails: Set<String> = {
        var out = Set<String>()
        for (code, aliases) in LedgerQueryRules.currencyMentions {
            out.insert(AssistantRouterRules.normalize(code))
            for a in aliases { out.insert(AssistantRouterRules.normalize(a)) }
        }
        for w in ["块", "元", "块钱", "元钱", "钱", "镑", "欧", "刀", "毛"] {
            out.insert(AssistantRouterRules.normalize(w))
        }
        return out
    }()

    struct ConnectorHit {
        let text: String
        let range: NSRange
    }

    /// 窗口里的全部连接词（保序、去重叠，长的赢）。
    static func connectors(in ns: NSString, window: NSRange) -> [ConnectorHit] {
        guard window.length > 0 else { return [] }
        var raw: [ConnectorHit] = []

        func scan(_ needle: String, requireWordBoundary: Bool) {
            var searchFrom = window.location
            let windowEnd = window.location + window.length
            while searchFrom < windowEnd {
                let r = ns.range(of: needle,
                                 options: [.caseInsensitive],
                                 range: NSRange(location: searchFrom, length: windowEnd - searchFrom))
                guard r.location != NSNotFound else { return }
                if !requireWordBoundary || isWordBounded(r, in: ns) {
                    raw.append(ConnectorHit(text: needle, range: r))
                }
                searchFrom = r.location + max(1, r.length)
            }
        }

        for c in cjkConnectors { scan(c, requireWordBoundary: false) }
        for c in symbolConnectors { scan(c, requireWordBoundary: false) }
        for c in latinWordConnectors { scan(c, requireWordBoundary: true) }

        // 保序 + 去重叠（同一位置上长的赢）
        raw.sort { a, b in
            a.range.location != b.range.location
                ? a.range.location < b.range.location
                : a.range.length > b.range.length
        }
        var out: [ConnectorHit] = []
        var occupiedEnd = -1
        for hit in raw {
            guard hit.range.location >= occupiedEnd else { continue }
            out.append(hit)
            occupiedEnd = hit.range.location + hit.range.length
        }
        return out
    }

    private static func isWordBounded(_ r: NSRange, in ns: NSString) -> Bool {
        func isAlnum(_ s: String) -> Bool {
            guard let ch = s.unicodeScalars.first else { return false }
            return CharacterSet.alphanumerics.contains(ch)
        }
        if r.location > 0 {
            let before = ns.substring(with: NSRange(location: r.location - 1, length: 1))
            if isAlnum(before) { return false }
        }
        let end = r.location + r.length
        if end < ns.length {
            let after = ns.substring(with: NSRange(location: end, length: 1))
            if isAlnum(after) { return false }
        }
        return true
    }

    /// 前一个金额与切点之间那段字：空白 / 标点 / 一个钱的说法 —— 都算「紧跟」。
    static func gapIsMoneyTailOnly(_ gap: String) -> Bool {
        let normalized = AssistantRouterRules.normalize(gap)
        if normalized.isEmpty { return true }
        let stripped = normalized.trimmingCharacters(
            in: CharacterSet(charactersIn: ".,;:!?、，。；·-"))
        if stripped.isEmpty { return true }
        return moneyTails.contains(stripped)
    }

    // MARK: - 3. 切分

    /// 一次切分的产物。
    struct Result {
        var segments: [String]
        /// 每个切点用了哪条规则（R1 / R2 / R3），只给报告读。
        var rules: [String]
    }

    /// ⚠️ 输入应当是 `dayPrior` **剪掉日期短语之后**的句子（同生产 `resolve` 的顺序纪律）。
    ///
    /// - Parameter requireConnector: 真 = **只在显式连接词处切**（臂 A′ 的保守档）：
    ///   两个金额之间一个连接词都没有时**不切**，那一段就带着两个金额留在原地，
    ///   由调用方按今天的生产行为落到 `multipleAmounts` 拒绝上。
    static func split(_ text: String, amounts: [AmountHit],
                      requireConnector: Bool = false) -> Result {
        guard amounts.count >= 2 else { return Result(segments: [text], rules: []) }
        let ns = text as NSString
        var cuts: [NSRange] = []
        var rules: [String] = []

        for i in 0..<(amounts.count - 1) {
            let leftEnd = amounts[i].range.location + amounts[i].range.length
            let rightStart = amounts[i + 1].range.location
            let window = NSRange(location: leftEnd, length: max(0, rightStart - leftEnd))
            let hits = connectors(in: ns, window: window)

            if let r1 = hits.first(where: { hit in
                let gap = ns.substring(with: NSRange(location: leftEnd,
                                                     length: hit.range.location - leftEnd))
                return gapIsMoneyTailOnly(gap)
            }) {
                cuts.append(r1.range)
                rules.append("R1(\(r1.text))")
            } else if let r2 = hits.last {
                cuts.append(r2.range)
                rules.append("R2(\(r2.text))")
            } else if requireConnector {
                rules.append("NO-CUT")
            } else {
                cuts.append(NSRange(location: leftEnd, length: 0))
                rules.append("R3")
            }
        }

        var segments: [String] = []
        var cursor = 0
        for cut in cuts {
            let length = max(0, cut.location - cursor)
            segments.append(trim(ns.substring(with: NSRange(location: cursor, length: length))))
            cursor = cut.location + cut.length
        }
        segments.append(trim(ns.substring(from: min(cursor, ns.length))))
        return Result(segments: segments, rules: rules)
    }

    static func trim(_ s: String) -> String {
        var out = s.trimmingCharacters(in: .whitespacesAndNewlines)
        let junk = CharacterSet(charactersIn: " \t,.;:、，。；·")
        while let f = out.unicodeScalars.first, junk.contains(f) { out.removeFirst() }
        while let l = out.unicodeScalars.last, junk.contains(l) { out.removeLast() }
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - 4. 歧义档（⚠️ 原型自己的三条闸，生产代码里没有）

    enum Ambiguity: String {
        /// 「两杯咖啡各 4.5」/「two coffees at 3.20 each」—— 一个金额、说不清几笔。
        case sharedStructure
        /// 「… 一共 77」—— 有一个数是合计，不是一笔。
        case totalMentioned
        /// 「30 到 50」—— 区间不是两笔。
        case amountRange
    }

    static let eachMarkers = ["各", "每人", "每个", "每杯",
                              "each", "apiece", "chacun", "chacune",
                              "jeweils", "cada uno", "cada um"]
    /// ⛔ 裸 `total` 不收：`Total` 是法国的连锁加油站（同生产那条「短词会夹在真店名里」的碑）。
    static let totalMarkers = ["一共", "总共", "合计", "总计", "共计",
                               "in total", "altogether", "total of",
                               "au total", "insgesamt", "en total", "no total"]
    static let rangeMarkers = ["到", "至", "between", "entre", "zwischen", "bis"]

    /// ⚠️ 判据顺序固定（报告要可复现）。
    static func ambiguity(_ text: String, amounts: [AmountHit]) -> Ambiguity? {
        let ns = text as NSString
        let lowered = text.lowercased()

        // ① 「各 / each」：只在**贴着某个金额**（前后 6 个 UTF-16 单元内）时算数。
        for marker in eachMarkers {
            var from = 0
            while from < ns.length {
                let r = (lowered as NSString).range(
                    of: marker, options: [], range: NSRange(location: from, length: ns.length - from))
                guard r.location != NSNotFound else { break }
                for a in amounts {
                    let aEnd = a.range.location + a.range.length
                    let mEnd = r.location + r.length
                    if (r.location >= aEnd && r.location - aEnd <= 6)
                        || (a.range.location >= mEnd && a.range.location - mEnd <= 6) {
                        return .sharedStructure
                    }
                }
                from = r.location + max(1, r.length)
            }
        }

        // ② 「一共 / in total」：只在有 ≥2 个金额时算数（一个金额时它就是那一笔本身）。
        if amounts.count >= 2 {
            for marker in totalMarkers where lowered.contains(marker.lowercased()) {
                return .totalMentioned
            }
        }

        // ③ 区间词：必须落在**两个金额之间**。
        if amounts.count >= 2 {
            for i in 0..<(amounts.count - 1) {
                let leftEnd = amounts[i].range.location + amounts[i].range.length
                let rightStart = amounts[i + 1].range.location
                guard rightStart > leftEnd else { continue }
                let window = ns.substring(with: NSRange(location: leftEnd,
                                                        length: rightStart - leftEnd))
                let w = window.lowercased()
                for marker in rangeMarkers {
                    if marker.unicodeScalars.allSatisfy({ $0.isASCII }) {
                        // 拉丁区间词过词边界
                        let wns = w as NSString
                        let r = wns.range(of: marker)
                        if r.location != NSNotFound, isWordBounded(r, in: wns) { return .amountRange }
                    } else if w.contains(marker) {
                        return .amountRange
                    }
                }
            }
        }
        return nil
    }
}
