//
//  Arms.swift —— 两条臂
//
//  ⭐ 共同点（两臂**逐字相同**的那一半，这样对照才算数）：
//   · 生产的措辞拒绝档 `LedgerSentenceRules.refusal` 先跑（未来 / 退款 / 周期账）；
//   · 日期由生产的 `LedgerSentenceRules.dayPrior` 剪一次，**一句话说一次、管所有段**；
//   · 金额 / 币种 / 档位 / 商户五道闸 / 分类 —— 全部走生产的 `LedgerSentenceRules.resolve`，
//     每段一次，⛔ 探针一个字都不重写；
//   · 原型的三条歧义闸（各 / 一共 / 区间）两臂都挂 —— 它们与「切点从哪来」正交，
//     只挂一边的话对照量到的就不是切分了。
//
//  ⭐ 不同点（**唯一**的不同点）：切点从哪来。
//   · 臂 A：纯代码（`MultiSplit.split`），模型每段各调一次（N 段 = N 次调用）；
//   · 臂 B：模型一次调用给出「每段的商户词」，代码把商户词在原句里定位、就近配数字，
//     再由配对结果反推段边界。金额仍然全代码解析（⛔ 模型碰不到数字）。
//

import Foundation
import FoundationModels

struct ProbeEntry {
    var merchant: String?
    var amount: Double?
    var amountToken: String?
    var currency: String
    var category: String?
    var entryKind: LedgerQueryKind?
    /// 这一笔是从哪一段抽出来的（报告与「归属」判据都读它）。
    var segment: String
}

struct ArmOutcome {
    var entries: [ProbeEntry] = []
    var refusal: String?
    var day: LedgerSentenceDay = .today
    var daySaid: Bool = false
    var modelCalls: Int = 0
    var seconds: Double = 0
    var diagnostics: [String] = []
    var error: String?
    /// 切分器给出的段（臂 A）或模型给出的商户词（臂 B）—— 报告里逐条印。
    var trace: String = ""
    /// 臂 B：模型说这句话里有几段（数组长度，含重复）。臂 B′ 的闸门读它。
    var modelSegmentCount: Int?
}

enum Arms {

    static let options = AssistantModelOptions.standard

    /// ⭐ 每次调用都开全新 session（生产姿势，P3 的结论）。
    static func generate(prompt: String, schema: GenerationSchema) async -> Result<GeneratedContent, Error> {
        do {
            let session = LanguageModelSession()
            let response = try await session.respond(to: prompt, schema: schema, options: options)
            return .success(response.content)
        } catch {
            return .failure(error)
        }
    }

    static func errorTag(_ error: Error) -> String {
        if let g = error as? LanguageModelSession.GenerationError {
            switch g {
            case .exceededContextWindowSize: return "exceededContextWindowSize"
            case .assetsUnavailable:         return "assetsUnavailable"
            case .guardrailViolation:        return "guardrailViolation"
            case .unsupportedGuide:          return "unsupportedGuide"
            case .unsupportedLanguageOrLocale: return "unsupportedLanguageOrLocale"
            case .decodingFailure:           return "decodingFailure"
            case .rateLimited:               return "rateLimited"
            case .concurrentRequests:        return "concurrentRequests"
            case .refusal:                   return "refusal"
            @unknown default:                return "unknownGenerationError"
            }
        }
        return String(describing: error).prefix(60).description
    }

    // MARK: - 两臂共同的前半段

    struct Preamble {
        var refusal: String?
        var day: LedgerSentenceDay = .today
        var daySaid: Bool = false
        var remainder: String = ""
        var amounts: [MultiSplit.AmountHit] = []
        var drift: String?
    }

    static func preamble(_ text: String) -> Preamble {
        var p = Preamble()
        if let r = LedgerSentenceRules.refusal(for: text) {
            p.refusal = r.rawValue
            return p
        }
        let (day, said, remainder) = LedgerSentenceRules.dayPrior(text)
        p.day = day; p.daySaid = said; p.remainder = remainder
        p.amounts = MultiSplit.amountHits(in: remainder)
        p.drift = MultiSplit.verifyAgainstProduction(remainder, p.amounts)
        if let a = MultiSplit.ambiguity(remainder, amounts: p.amounts) {
            p.refusal = a.rawValue
        }
        return p
    }

    // MARK: - 臂 A：代码切分 → 每段独立跑现有单笔链

    static func armA(text: String,
                     categories: [String],
                     currencies: [String],
                     home: String,
                     schema: GenerationSchema?) async -> ArmOutcome {
        let started = Date()
        var out = ArmOutcome()
        let p = preamble(text)
        out.day = p.day; out.daySaid = p.daySaid
        if let drift = p.drift { out.diagnostics.append(drift) }
        if let refusal = p.refusal {
            out.refusal = refusal
            out.seconds = Date().timeIntervalSince(started)
            out.trace = "REFUSED-BEFORE-SPLIT"
            return out
        }

        // ⭐ 只有一个金额 ⇒ 结构上不切（现有单笔链原样走一遍，输入是**原话**）。
        if p.amounts.count <= 1 {
            let r = await resolveSegment(text, raw: nil, categories: categories,
                                         currencies: currencies, home: home, schema: schema)
            out.modelCalls += r.calls
            if let e = r.error { out.error = e }
            out.entries = [r.entry]
            out.trace = "NO-SPLIT(n=\(p.amounts.count)) model\(r.raw)"
            out.seconds = Date().timeIntervalSince(started)
            return out
        }

        let result = MultiSplit.split(p.remainder, amounts: p.amounts)
        var raws: [String] = []
        for seg in result.segments {
            let r = await resolveSegment(seg, raw: nil, categories: categories,
                                         currencies: currencies, home: home, schema: schema)
            out.modelCalls += r.calls
            if let e = r.error, out.error == nil { out.error = e }
            out.entries.append(r.entry)
            raws.append(r.raw)
        }
        out.trace = "SPLIT[\(result.rules.joined(separator: " "))] "
            + result.segments.map { "«\($0)»" }.joined(separator: " ")
            + "  model" + raws.joined(separator: "")
        out.seconds = Date().timeIntervalSince(started)
        return out
    }

    // MARK: - 臂 A′：只在**显式连接词**处切（保守档）
    //
    // ⭐ 它给的是一个**设计杠杆的价钱**：切不出连接词就不切，那一段照今天的生产行为
    //    落到 `multipleAmounts` 一次明确拒绝上（看得见的失败）。
    //    赢的是「误切归零」，赔的是「无连接词纯并列」那一族整族记不了。
    static func armAPrime(text: String,
                          categories: [String],
                          currencies: [String],
                          home: String,
                          schema: GenerationSchema?) async -> ArmOutcome {
        let started = Date()
        var out = ArmOutcome()
        let p = preamble(text)
        out.day = p.day; out.daySaid = p.daySaid
        if let refusal = p.refusal {
            out.refusal = refusal
            out.trace = "REFUSED-BEFORE-SPLIT"
            out.seconds = Date().timeIntervalSince(started)
            return out
        }
        if p.amounts.count <= 1 {
            let r = await resolveSegment(text, raw: nil, categories: categories,
                                         currencies: currencies, home: home, schema: schema)
            out.modelCalls += r.calls
            out.entries = [r.entry]
            out.trace = "NO-SPLIT(n=\(p.amounts.count))"
            out.seconds = Date().timeIntervalSince(started)
            return out
        }
        let result = MultiSplit.split(p.remainder, amounts: p.amounts, requireConnector: true)
        // ⭐ 还有段带着两个金额 ⇒ 今天的生产行为：一次明确拒绝，⛔ 不挑一个记下去。
        if result.segments.contains(where: { LedgerSentenceRules.amountTokens(in: $0).count >= 2 }) {
            out.refusal = LedgerSentenceRefusal.multipleAmounts.rawValue
            out.trace = "CONNECTOR-REQUIRED → \(result.rules.joined(separator: " ")) → 拒绝"
            out.seconds = Date().timeIntervalSince(started)
            return out
        }
        for seg in result.segments {
            let r = await resolveSegment(seg, raw: nil, categories: categories,
                                         currencies: currencies, home: home, schema: schema)
            out.modelCalls += r.calls
            out.entries.append(r.entry)
        }
        out.trace = "SPLIT′[\(result.rules.joined(separator: " "))] "
            + result.segments.map { "«\($0)»" }.joined(separator: " ")
        out.seconds = Date().timeIntervalSince(started)
        return out
    }

    // MARK: - 臂 O：**理想切分**（段边界直接取语料里的期望段）
    //
    // ⭐ 它不是一个方案，是一把**尺子**：回答「假如切分器永远切对，现有单笔链
    //    能到多少」。臂 A / 臂 B 与它的差 = **切分本身**赔掉的那一段；
    //    它自己离 100% 的差 = **现有单笔链**本来就有的失败（与本方案无关）。
    static func armOracle(text: String,
                          segments: [String],
                          categories: [String],
                          currencies: [String],
                          home: String,
                          schema: GenerationSchema?) async -> ArmOutcome {
        let started = Date()
        var out = ArmOutcome()
        let p = preamble(text)
        out.day = p.day; out.daySaid = p.daySaid
        if let refusal = p.refusal {
            out.refusal = refusal
            out.seconds = Date().timeIntervalSince(started)
            out.trace = "REFUSED-BEFORE-SPLIT"
            return out
        }
        var raws: [String] = []
        for seg in segments {
            let r = await resolveSegment(seg, raw: nil, categories: categories,
                                         currencies: currencies, home: home, schema: schema)
            out.modelCalls += r.calls
            if let e = r.error, out.error == nil { out.error = e }
            out.entries.append(r.entry)
            raws.append(r.raw)
        }
        out.trace = "ORACLE " + segments.map { "«\($0)»" }.joined(separator: " ")
            + "  model" + raws.joined(separator: "")
        out.seconds = Date().timeIntervalSince(started)
        return out
    }

    /// 一段 → 一笔。**整条都是生产代码**：prompt / schema / resolve 一个字没改。
    /// `raw` 非 nil 时跳过模型那一跳（臂 B 用：商户词已经有了）。
    private static func resolveSegment(_ segment: String,
                                       raw: [String: String]?,
                                       categories: [String],
                                       currencies: [String],
                                       home: String,
                                       schema: GenerationSchema?)
        async -> (entry: ProbeEntry, calls: Int, error: String?, raw: String) {
        var values: [String: String] = raw ?? [:]
        var calls = 0
        var err: String?
        var rawNote = ""
        if raw == nil, let schema {
            calls = 1
            switch await generate(prompt: LedgerSentenceSchema.prompt(utterance: segment),
                                  schema: schema) {
            case .success(let content): values = LedgerSentenceSchema.decode(content)
            case .failure(let error):   err = errorTag(error)
            }
            rawNote = "«\(values["merchant"] ?? "·")»"
        }
        let draft = LedgerSentenceRules.resolve(utterance: segment, raw: values,
                                                categories: categories,
                                                currencies: currencies,
                                                homeCurrency: home)
        let entry = ProbeEntry(merchant: draft.merchant,
                               amount: draft.amount,
                               amountToken: draft.amountToken,
                               currency: draft.currency,
                               category: draft.category,
                               entryKind: draft.kind,
                               segment: segment)
        return (entry, calls, err, rawNote)
    }

    // MARK: - 臂 B：模型侧切分（窄 schema：只给「每段的商户词」）

    /// ⚠️ 刻意**没有** amount / currency / date 任何一格 —— 与生产 `LedgerSentenceSchema`
    /// 同一条纪律（数字不给模型）。这里多出来的只有「一句话里有几段」这个信息，
    /// 而它由数组长度携带。
    static func segmentsSchema() throws -> GenerationSchema {
        let item = DynamicGenerationSchema(type: String.self)
        let array = DynamicGenerationSchema(arrayOf: item, minimumElements: 1, maximumElements: 4)
        let root = DynamicGenerationSchema(
            name: "ledgerSentenceSegments",
            description: "The purchases the user is describing in one sentence.",
            properties: [
                .init(name: "merchants",
                      description: "One entry per separate purchase, in the order they appear in the sentence: the shop, restaurant or person the user paid, copied word for word. A shop name that contains \"and\", \"&\" or \"und\" is ONE shop, not two.",
                      schema: array,
                      isOptional: false)
            ])
        return try GenerationSchema(root: root, dependencies: [])
    }

    static func segmentsPrompt(utterance: String) -> String {
        """
        The user just told a personal expense-tracking app about one or more purchases they already made, all in one sentence.
        List the shops, restaurants or people they paid — ONE entry per separate purchase, in the order they appear, copied word for word from their sentence.
        A shop name can itself contain "and", "&" or "und" — keep such a name whole: "Marks and Spencer" is ONE shop, "Fish & Chips" is ONE shop.
        Do NOT read any amount, price, currency or date out of the sentence — the app reads those itself.
        For "Starbucks 4.50 and Uber 12" the answer is Starbucks, Uber.
        For "Marks and Spencer 20" the answer is Marks and Spencer.
        For "星巴克 32 打车 45" the answer is 星巴克, 打车.

        User sentence: \(utterance)
        """
    }

    static func decodeMerchants(_ content: GeneratedContent) -> [String] {
        if let list = try? content.value([String].self, forProperty: "merchants") {
            return list.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        }
        return []
    }

    static func armB(text: String,
                     categories: [String],
                     currencies: [String],
                     home: String,
                     schema: GenerationSchema) async -> ArmOutcome {
        let started = Date()
        var out = ArmOutcome()
        let p = preamble(text)
        out.day = p.day; out.daySaid = p.daySaid
        if let drift = p.drift { out.diagnostics.append(drift) }
        if let refusal = p.refusal {
            out.refusal = refusal
            out.seconds = Date().timeIntervalSince(started)
            out.trace = "REFUSED-BEFORE-SPLIT"
            return out
        }

        // ⭐ **一次**调用（与臂 A 的 N 次成对照）。输入是剪掉日期之后的句子，
        //    这样模型给的商户词与代码算出来的金额位置在同一套坐标里。
        out.modelCalls = 1
        var merchants: [String] = []
        switch await generate(prompt: segmentsPrompt(utterance: p.remainder), schema: schema) {
        case .success(let content): merchants = decodeMerchants(content)
        case .failure(let error):   out.error = errorTag(error)
        }
        out.trace = "MODEL[\(merchants.count)] " + merchants.map { "«\($0)»" }.joined(separator: " ")
        out.modelSegmentCount = merchants.count

        let ns = p.remainder as NSString

        // ① 商户词在原句里定位（顺序扫，一个位置只用一次）
        struct Located { let text: String; let range: NSRange }
        var located: [Located] = []
        var cursor = 0
        for m in merchants {
            guard cursor < ns.length else { break }
            let r = ns.range(of: m, options: [.caseInsensitive],
                             range: NSRange(location: cursor, length: ns.length - cursor))
            guard r.location != NSNotFound else {
                out.diagnostics.append("NOT-IN-SENTENCE(\(m))")
                continue
            }
            located.append(Located(text: m, range: r))
            cursor = r.location + max(1, r.length)
        }

        // ② 就近配数字（全局最小距离贪心）——⛔ 金额永远由代码给，配不上就落一个没商户的笔。
        var pairs: [(amount: MultiSplit.AmountHit, merchant: Located?)] = []
        var freeMerchants = Array(located.indices)
        var freeAmounts = Array(p.amounts.indices)
        var assignment: [Int: Int] = [:]   // amountIndex -> merchantIndex
        while !freeMerchants.isEmpty && !freeAmounts.isEmpty {
            var best: (a: Int, m: Int, d: Int)?
            for ai in freeAmounts {
                for mi in freeMerchants {
                    let d = distance(p.amounts[ai].range, located[mi].range)
                    if best == nil || d < best!.d { best = (ai, mi, d) }
                }
            }
            guard let b = best else { break }
            assignment[b.a] = b.m
            freeAmounts.removeAll { $0 == b.a }
            freeMerchants.removeAll { $0 == b.m }
        }
        for ai in p.amounts.indices {
            pairs.append((p.amounts[ai], assignment[ai].map { located[$0] }))
        }
        if !freeMerchants.isEmpty {
            out.diagnostics.append("UNPAIRED-MERCHANTS(\(freeMerchants.map { located[$0].text }.joined(separator: "|")))")
        }
        if merchants.count != p.amounts.count {
            out.diagnostics.append("COUNT-MISMATCH(model=\(merchants.count) amounts=\(p.amounts.count))")
        }

        // ③ 由配对结果反推段边界（每一对的跨度 → 相邻跨度之间取中点）
        var spans: [(lo: Int, hi: Int, merchant: String?)] = []
        for pair in pairs {
            var lo = pair.amount.range.location
            var hi = pair.amount.range.location + pair.amount.range.length
            if let m = pair.merchant {
                lo = min(lo, m.range.location)
                hi = max(hi, m.range.location + m.range.length)
            }
            spans.append((lo, hi, pair.merchant?.text))
        }
        spans.sort { $0.lo < $1.lo }

        var boundaries: [Int] = [0]
        for i in 0..<max(0, spans.count - 1) {
            let a = spans[i], b = spans[i + 1]
            boundaries.append(b.lo > a.hi ? (a.hi + b.lo) / 2 : b.lo)
        }
        boundaries.append(ns.length)

        for i in spans.indices {
            let lo = max(0, min(boundaries[i], ns.length))
            let hi = max(lo, min(boundaries[i + 1], ns.length))
            let segment = MultiSplit.trim(ns.substring(with: NSRange(location: lo, length: hi - lo)))
            var raw: [String: String] = [:]
            if let m = spans[i].merchant { raw["merchant"] = m }
            let r = await resolveSegment(segment, raw: raw,
                                         categories: categories,
                                         currencies: currencies,
                                         home: home, schema: nil)
            out.entries.append(r.entry)
        }
        out.seconds = Date().timeIntervalSince(started)
        return out
    }

    private static func distance(_ a: NSRange, _ b: NSRange) -> Int {
        let aEnd = a.location + a.length, bEnd = b.location + b.length
        if a.location < bEnd && b.location < aEnd { return 0 }
        return a.location >= bEnd ? a.location - bEnd : b.location - aEnd
    }
}
