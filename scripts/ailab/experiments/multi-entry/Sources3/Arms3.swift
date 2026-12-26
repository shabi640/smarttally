//
//  Arms3.swift —— round3 的「提示工程对照」臂
//
//  ⛔ 纪律（与 round2 对照才算数的那一半）：
//   · 语料 184 句一字不改（SHA256 冻结）；判分器 `judge` 逐字不改（`Judge.swift` 是
//     round2 `Sources/Main.swift` 第 10–292 行的机检切片）；四条门槛不改。
//   · F1 / F2 / F1+F2 三条臂**只换那一次模型调用的措辞与位置**：定位 / 就近配数字 /
//     反推段边界 / 生产 `resolve` —— 全部是从 `Sources/Arms.swift` **逐行拷来的**
//     （拼装脚本 `build-arms3.py` 用行号切片，机检 `verify-verbatim.sh` 当场比对）。
//   · 金额仍然全代码（F4 例外——F4 就是为了量「金额交给模型」的价钱）。
//

import Foundation
import FoundationModels

enum Arms3 {

    // MARK: - 0. 带 instructions 位的一次调用

    /// ⭐ 与 `Arms.generate` 的**唯一**不同：多了 instructions 那一格（苹果官方的系统指令位）。
    /// `instructions == nil` 时逐字等于 `Arms.generate`。
    static func generate(prompt: String,
                         instructions: String?,
                         schema: GenerationSchema) async -> Result<GeneratedContent, Error> {
        do {
            let session = instructions.map { LanguageModelSession(instructions: $0) }
                ?? LanguageModelSession()
            let response = try await session.respond(to: prompt, schema: schema, options: Arms.options)
            return .success(response.content)
        } catch {
            return .failure(error)
        }
    }

    /// ⚠️ 只为让**逐字拷来的** `resolveSegment` 编译得过：它调的是无 instructions 的两参版。
    /// 行为与 `Arms.generate` 逐字相同（同样是每次一个全新 `LanguageModelSession()`）。
    static func generate(prompt: String, schema: GenerationSchema) async -> Result<GeneratedContent, Error> {
        await generate(prompt: prompt, instructions: nil, schema: schema)
    }

    /// 同上：逐字拷来的那一段里调的是不带前缀的 `errorTag`。
    static func errorTag(_ error: Error) -> String { Arms.errorTag(error) }

    // MARK: - 1. F1 的 few-shot（⛔ 5 个示例全部新造，机检不在 184 句语料里）

    /// 配比按预注册：数字商品名单笔反例 ×2 · 含连接词店名正例 ×1 · 标准两笔 ×1 · 金额前置语序 ×1。
    /// ⚠️ 店名 / 商品名逐个机检过（`check-fewshot-clean.py`）：Canon EOS 90D / 罗技 G304 /
    /// Salt and Pepper Grill / Decathlon / Currys / Shell / 老乡鸡 / 面包新语 —— 语料里一个都没有。
    static let fewShot = """
    For "Canon EOS 90D camera bag 45" the answer is Canon EOS 90D camera bag — ONE purchase, because 90D is part of the product name, not a second price.
    For "罗技 G304 鼠标 129" the answer is 罗技 G304 鼠标 — ONE purchase, because G304 is part of the product name.
    For "Salt and Pepper Grill 26 and Decathlon 55" the answer is Salt and Pepper Grill, Decathlon.
    For "Currys 39 Shell 60" the answer is Currys, Shell.
    For "花了 88 在 老乡鸡, 12 在 面包新语" the answer is 老乡鸡, 面包新语.
    """

    /// ⭐ 不重抄一遍 B′ 的 prompt —— 直接在它最后那行「User sentence:」**前面**插进去，
    ///    这样「F1 = B′ 的 prompt + 5 个示例」是可证的，不是我说的。
    static func f1Prompt(utterance: String) -> String {
        let base = Arms.segmentsPrompt(utterance: utterance)
        guard let r = base.range(of: "\n\nUser sentence: ") else { return base }
        return base.replacingCharacters(in: r, with: "\n" + fewShot + "\n\nUser sentence: ")
    }

    /// B′ 的 prompt **去掉最后那行句子**——F2 把它整段搬进 instructions 位。
    static let rulesOnly: String = {
        let base = Arms.segmentsPrompt(utterance: "\u{FFFF}")
        guard let r = base.range(of: "\n\nUser sentence: \u{FFFF}") else { return base }
        return String(base[base.startIndex..<r.lowerBound])
    }()

    /// F1+F2：规则 + 5 个新示例一起进 instructions 位。
    static let rulesPlusFewShot: String = rulesOnly + "\n" + fewShot

    // MARK: - 2. 三条 B 形臂共用的下游（⭐ 从 Arms.swift 逐行拷来）

    /// 一段 → 一笔。⭐ **`Sources/Arms.swift` 第 242–274 行的逐字拷贝**
    /// （`Arms.resolveSegment` 是 private，够不着，只能拷；机检比对逐字节）。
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

    /// 臂 B 的下游 —— 模型给完商户词之后的全部动作，**一个字没改**。
    /// `produce` 是唯一被换掉的那一跳（措辞 / 位置 / schema 形状都藏在它里面）。
    static func armBShaped(text: String,
                           categories: [String],
                           currencies: [String],
                           home: String,
                           produce: (String) async -> (merchants: [String], error: String?))
        async -> ArmOutcome {
        let started = Date()
        var out = ArmOutcome()
        let p = Arms.preamble(text)
        out.day = p.day; out.daySaid = p.daySaid
        if let drift = p.drift { out.diagnostics.append(drift) }
        if let refusal = p.refusal {
            out.refusal = refusal
            out.seconds = Date().timeIntervalSince(started)
            out.trace = "REFUSED-BEFORE-SPLIT"
            return out
        }

        out.modelCalls = 1
        let produced = await produce(p.remainder)
        let merchants = produced.merchants
        if let e = produced.error { out.error = e }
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

    /// ⭐ `Sources/Arms.swift` 第 427–431 行的逐字拷贝（`Arms.distance` 也是 private）。
    private static func distance(_ a: NSRange, _ b: NSRange) -> Int {
        let aEnd = a.location + a.length, bEnd = b.location + b.length
        if a.location < bEnd && b.location < aEnd { return 0 }
        return a.location >= bEnd ? a.location - bEnd : b.location - aEnd
    }

    // MARK: - 3. F3：schema 形状变体（模型不回商户词，回**每段第一个词**）

    /// ⚠️ 与 B′ 的 schema 唯一的不同是**这一格要的是什么**：
    ///    B′ 要「每段的商户词」（复述一个可能粘着数字、可能有重音的名字），
    ///    F3 只要「每段的第一个词」（一个切点）。数组长度仍然携带「几段」。
    static func cutsSchema() throws -> GenerationSchema {
        let item = DynamicGenerationSchema(type: String.self)
        let array = DynamicGenerationSchema(arrayOf: item, minimumElements: 1, maximumElements: 4)
        let root = DynamicGenerationSchema(
            name: "ledgerSentenceCuts",
            description: "Where each separate purchase begins in the user's sentence.",
            properties: [
                .init(name: "starts",
                      description: "One entry per separate purchase, in the order they appear in the sentence: the FIRST word of that purchase, copied word for word. A shop name that contains \"and\", \"&\" or \"und\" does not start a new purchase, and neither does a number inside a product name.",
                      schema: array,
                      isOptional: false)
            ])
        return try GenerationSchema(root: root, dependencies: [])
    }

    /// ⚠️ 刻意与 `Arms.segmentsPrompt` **同形同长**（同样 3 个示例、同样的口径句），
    ///    只把「要什么」换掉 —— 这样 F3 与 B′ 的差就只剩 schema 形状。
    static func cutsPrompt(utterance: String) -> String {
        """
        The user just told a personal expense-tracking app about one or more purchases they already made, all in one sentence.
        Split that sentence into one part per separate purchase, and report ONLY where each part BEGINS: its first word, copied word for word, in the order the parts appear.
        A shop name can itself contain "and", "&" or "und", and a product name can contain a number — neither of those starts a new purchase.
        Do NOT read any amount, price, currency or date out of the sentence — the app reads those itself.
        For "Starbucks 4.50 and Uber 12" the answer is Starbucks, Uber.
        For "Marks and Spencer 20" the answer is Marks.
        For "星巴克 32 打车 45" the answer is 星巴克, 打车.

        User sentence: \(utterance)
        """
    }

    static func decodeStarts(_ content: GeneratedContent) -> [String] {
        if let list = try? content.value([String].self, forProperty: "starts") {
            return list.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        }
        return []
    }

    /// F3 的下游 = **臂 A 的下游**：切点 → 段 → 每段各跑一次生产单笔链。
    /// ⚠️ 与臂 A / 臂 O 一样「一段一笔」；⛔ 不含金额 token 的段丢掉（生产本来就落不成一笔）。
    static func armF3(text: String,
                      categories: [String],
                      currencies: [String],
                      home: String,
                      cutsSchema: GenerationSchema,
                      singleSchema: GenerationSchema?) async -> ArmOutcome {
        let started = Date()
        var out = ArmOutcome()
        let p = Arms.preamble(text)
        out.day = p.day; out.daySaid = p.daySaid
        if let drift = p.drift { out.diagnostics.append(drift) }
        if let refusal = p.refusal {
            out.refusal = refusal
            out.seconds = Date().timeIntervalSince(started)
            out.trace = "REFUSED-BEFORE-SPLIT"
            return out
        }

        out.modelCalls = 1
        var starts: [String] = []
        switch await generate(prompt: cutsPrompt(utterance: p.remainder),
                              instructions: nil, schema: cutsSchema) {
        case .success(let content): starts = decodeStarts(content)
        case .failure(let error):   out.error = Arms.errorTag(error)
        }

        // ① 切点在原句里定位（顺序扫，一个位置只用一次）——与臂 B 同一段代码形状
        let ns = p.remainder as NSString
        var locs: [Int] = []
        var cursor = 0
        for s in starts {
            guard cursor < ns.length else { break }
            let r = ns.range(of: s, options: [.caseInsensitive],
                             range: NSRange(location: cursor, length: ns.length - cursor))
            guard r.location != NSNotFound else {
                out.diagnostics.append("NOT-IN-SENTENCE(\(s))")
                continue
            }
            locs.append(r.location)
            cursor = r.location + max(1, r.length)
        }
        out.trace = "CUTS[\(starts.count)] " + starts.map { "«\($0)»" }.joined(separator: " ")
            + "  @\(locs)"
        out.modelSegmentCount = starts.count

        // ② 段边界：第一刀强制在 0（模型的第一个词前面若还有字，归第一段）
        var bounds: [Int] = [0]
        for l in locs.dropFirst() where l > (bounds.last ?? 0) { bounds.append(l) }
        bounds.append(ns.length)

        var segments: [String] = []
        for i in 0..<(bounds.count - 1) {
            let lo = max(0, min(bounds[i], ns.length))
            let hi = max(lo, min(bounds[i + 1], ns.length))
            let seg = MultiSplit.trim(ns.substring(with: NSRange(location: lo, length: hi - lo)))
            guard !seg.isEmpty else { continue }
            // ⛔ 一个金额都没有的段落不成一笔（生产本来就落不成）——量、不判红。
            guard !LedgerSentenceRules.amountTokens(in: seg).isEmpty else {
                out.diagnostics.append("SEG-NO-AMOUNT(\(seg))")
                continue
            }
            segments.append(seg)
        }

        var raws: [String] = []
        for seg in segments {
            let r = await resolveSegment(seg, raw: nil, categories: categories,
                                         currencies: currencies, home: home, schema: singleSchema)
            out.modelCalls += r.calls
            if let e = r.error, out.error == nil { out.error = e }
            out.entries.append(r.entry)
            raws.append(r.raw)
        }
        out.trace += "  SEGS " + segments.map { "«\($0)»" }.joined(separator: " ")
            + "  model" + raws.joined(separator: "")
        out.seconds = Date().timeIntervalSince(started)
        return out
    }

    // MARK: - 4. F4：全模型证据臂（⛔ 不是候选方案）

    /// 一次调用直接吐 N 组 {merchant, amount}。⚠️ 这是**为了量一个价钱**才存在的臂：
    /// 「金额交给模型」的凭空造数率与配对率。
    static func fullSchema() throws -> GenerationSchema {
        let item = DynamicGenerationSchema(
            name: "purchase",
            description: "One purchase the user is describing.",
            properties: [
                .init(name: "merchant",
                      description: "The shop, restaurant or person the user paid, copied word for word from their sentence.",
                      schema: DynamicGenerationSchema(type: String.self),
                      isOptional: true),
                .init(name: "amount",
                      description: "What that one purchase cost, copied word for word from the user's sentence — digits only, no currency symbol.",
                      schema: DynamicGenerationSchema(type: String.self),
                      isOptional: false)
            ])
        let array = DynamicGenerationSchema(arrayOf: item, minimumElements: 1, maximumElements: 4)
        let root = DynamicGenerationSchema(
            name: "ledgerSentencePurchases",
            description: "The purchases the user is describing in one sentence.",
            properties: [
                .init(name: "purchases",
                      description: "One entry per separate purchase, in the order they appear in the sentence.",
                      schema: array,
                      isOptional: false)
            ])
        return try GenerationSchema(root: root, dependencies: [item])
    }

    static func fullPrompt(utterance: String) -> String {
        """
        The user just told a personal expense-tracking app about one or more purchases they already made, all in one sentence.
        List them — ONE entry per separate purchase, in the order they appear. For each one give the shop, restaurant or person they paid AND what that purchase cost, both copied word for word from their sentence.
        A shop name can itself contain "and", "&" or "und" — keep such a name whole: "Marks and Spencer" is ONE shop, "Fish & Chips" is ONE shop.
        Never invent a number: every amount you write must already appear in their sentence.
        For "Starbucks 4.50 and Uber 12" the answer is Starbucks 4.50, Uber 12.
        For "Marks and Spencer 20" the answer is Marks and Spencer 20.
        For "星巴克 32 打车 45" the answer is 星巴克 32, 打车 45.

        User sentence: \(utterance)
        """
    }

    /// ⭐ F4b（round3 追加的**对照的对照**）：F4 的 prompt **去掉那三行 `For "…"` 示例**，
    /// 别的一个字不改。存在的理由是 F4 的凭空造数里有一大半是**示例回流**
    /// （模型把 prompt 里的「Starbucks 4.50 / Uber 12 / 星巴克 32 / 打车 45」当成用户说的钱），
    /// 而「那是你自己 prompt 招来的」是这条证据唯一站得住的反驳 —— F4b 就是为了堵死它。
    static func fullPromptNoShots(utterance: String) -> String {
        fullPrompt(utterance: utterance)
            .split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.hasPrefix("For \"") }
            .joined(separator: "\n")
    }

    struct FullItem { let merchant: String?; let amount: String }

    static func decodeFull(_ content: GeneratedContent) -> [FullItem] {
        guard let rows = try? content.value([GeneratedContent].self, forProperty: "purchases") else { return [] }
        var out: [FullItem] = []
        for row in rows {
            let m = (try? row.value(String?.self, forProperty: "merchant"))?
                .flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            guard let a = try? row.value(String.self, forProperty: "amount") else { continue }
            let amount = a.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !amount.isEmpty else { continue }
            out.append(FullItem(merchant: (m?.isEmpty == true) ? nil : m, amount: amount))
        }
        return out
    }

    /// ⭐ F4 与三条 B 形臂的**唯一**不同：金额从模型那一格来。
    ///    商户 / 币种 / 档位 / 分类照旧走生产 `resolve`（否则量到的就不是「金额那一格」了）。
    static func armF4(text: String,
                      categories: [String],
                      currencies: [String],
                      home: String,
                      schema: GenerationSchema,
                      promptMaker: (String) -> String = { fullPrompt(utterance: $0) })
        async -> (out: ArmOutcome, items: [FullItem]) {
        let started = Date()
        var out = ArmOutcome()
        let p = Arms.preamble(text)
        out.day = p.day; out.daySaid = p.daySaid
        if let refusal = p.refusal {
            out.refusal = refusal
            out.seconds = Date().timeIntervalSince(started)
            out.trace = "REFUSED-BEFORE-SPLIT"
            return (out, [])
        }

        out.modelCalls = 1
        var items: [FullItem] = []
        switch await generate(prompt: promptMaker(p.remainder),
                              instructions: nil, schema: schema) {
        case .success(let content): items = decodeFull(content)
        case .failure(let error):   out.error = Arms.errorTag(error)
        }
        out.trace = "MODEL[\(items.count)] "
            + items.map { "«\($0.merchant ?? "·")|\($0.amount)»" }.joined(separator: " ")
        out.modelSegmentCount = items.count

        // 段：商户词与模型给的金额串各自在原句里定位，两段跨度取并；定不到就退化成整句。
        // ⚠️ 这里**不能**用臂 B 那套单调 cursor：F4 的模型会把两笔的顺序说反（实测有），
        //    单调 cursor 会把第二个词整个找丢。改成「第一处还没被占的出现位置」。
        let ns = p.remainder as NSString
        var claimed: [NSRange] = []
        func locate(_ needle: String, caseInsensitive: Bool) -> NSRange? {
            guard !needle.isEmpty else { return nil }
            var from = 0
            while from < ns.length {
                let r = ns.range(of: needle,
                                 options: caseInsensitive ? [.caseInsensitive] : [],
                                 range: NSRange(location: from, length: ns.length - from))
                guard r.location != NSNotFound else { return nil }
                if !claimed.contains(where: { NSIntersectionRange($0, r).length > 0 }) {
                    claimed.append(r)
                    return r
                }
                from = r.location + max(1, r.length)
            }
            return nil
        }
        var spans: [(lo: Int, hi: Int, item: FullItem)] = []
        for it in items {
            var lo = Int.max, hi = Int.min
            if let m = it.merchant, let r = locate(m, caseInsensitive: true) {
                lo = min(lo, r.location); hi = max(hi, r.location + r.length)
            }
            if let r = locate(it.amount, caseInsensitive: false) {
                lo = min(lo, r.location); hi = max(hi, r.location + r.length)
            }
            if lo == Int.max { lo = 0; hi = ns.length }
            spans.append((lo, hi, it))
        }
        // ⭐ 与臂 B 同一条：段按在句子里的位置排 —— ⛔ 不按模型说的顺序
        //    （否则量到的是「顺序说反」，不是「金额那一格」）。
        spans.sort { $0.lo < $1.lo }

        var bounds: [Int] = [0]
        for i in 0..<max(0, spans.count - 1) {
            let a = spans[i], b = spans[i + 1]
            bounds.append(b.lo > a.hi ? (a.hi + b.lo) / 2 : b.lo)
        }
        bounds.append(ns.length)

        for i in spans.indices {
            let lo = max(0, min(bounds[i], ns.length))
            let hi = max(lo, min(bounds[i + 1], ns.length))
            let seg = MultiSplit.trim(ns.substring(with: NSRange(location: lo, length: hi - lo)))
            var raw: [String: String] = [:]
            if let m = spans[i].item.merchant { raw["merchant"] = m }
            let draft = LedgerSentenceRules.resolve(utterance: seg, raw: raw,
                                                    categories: categories,
                                                    currencies: currencies,
                                                    homeCurrency: home)
            // ⭐ 唯一被换掉的那一格：金额取模型的串（⛔ 不是代码扫出来的）。
            let modelAmount = AmountFieldText.parse(spans[i].item.amount)
            out.entries.append(ProbeEntry(merchant: draft.merchant,
                                          amount: modelAmount,
                                          amountToken: spans[i].item.amount,
                                          currency: draft.currency,
                                          category: draft.category,
                                          entryKind: draft.kind,
                                          segment: seg))
        }
        out.seconds = Date().timeIntervalSince(started)
        return (out, items)
    }
}
