//
//  Bench.swift —— 月回顾 AI 短评（`ReviewRemark`）在 AFM 3 上的输出闸实测（B059 · U53，2026-10-19）
//
//  ⭐ 只量不改：直编生产的 `finance/Services/ReviewRemark.swift`（它只 import Foundation + FoundationModels），
//    prompt 取 `ReviewRemark.prompt(...)`、判定取 `ReviewRemark.validated(...)` —— 两样都是生产本尊，一个字没重写。
//  ⚠️ 为什么不直接调 `ReviewRemark.generate`：它把模型原文吞掉（判掉 = nil，看不到判掉了什么），
//    所以这里自己发那一次 `respond`，**姿势逐字照 generate**：每次全新 `LanguageModelSession()`、
//    默认模型、**默认 GenerationOptions**（不是评测台的温度 0 —— 生产这一跳就是默认采样），再把原文交给 `validated`。
//  ⚠️ 默认采样 ⇒ 同一格多跑几次结果不同，所以每格重复 N 次（默认 5）。
//  ⚠️ 「判掉原因」是**诊断用的逐条复判**（`diagnose`，下面那张表抄自 `validated` 的判据顺序）；
//    判定本身只认生产 `validated` 的返回值，两者不一致的行记 `reasonMismatch`（应为 0，汇总里报）。
//  ⚠️ 月样本只给分类、不给商户：生产调用点（`ReviewView` 月回顾那一支）传的 `topMerchant` 取自
//    `final.topMerchants.first`，而月 / 周 digest 的 `topMerchants` 恒为空数组 ⇒ 月回顾里商户那一句事实结构上进不了 prompt。
//    分类名用的是 `TransactionManager.defaultCategoryNames` 各语言的播种名（用户在自己语言下首启时看到的那一份），
//    「未分类」用 `CategoryChip.displayName` 那条哨兵的各语言显示写法（译文表 `未分类` 那一行）。
//
//  用法：bench <输出 JSONL> [重复次数=5]
//

import Foundation
import FoundationModels
import NaturalLanguage

struct MonthSample {
    let id: String
    let category: String?
}

/// 六语月样本：播种分类、未分类与生产可达的 category=nil。
let samples: [String: [MonthSample]] = [
    "zh-Hans": [.init(id: "dining", category: "餐饮"), .init(id: "groceries", category: "日用"),
                .init(id: "transport", category: "交通"), .init(id: "bills", category: "账单"),
                .init(id: "uncategorized", category: "未分类"), .init(id: "no-category", category: nil)],
    "en": [.init(id: "dining", category: "Dining"), .init(id: "groceries", category: "Groceries"),
           .init(id: "transport", category: "Transport"), .init(id: "bills", category: "Bills"),
           .init(id: "uncategorized", category: "Uncategorized"), .init(id: "no-category", category: nil)],
    "fr": [.init(id: "dining", category: "Restaurants"), .init(id: "groceries", category: "Courses"),
           .init(id: "transport", category: "Transports"), .init(id: "bills", category: "Factures"),
           .init(id: "uncategorized", category: "Non classé"), .init(id: "no-category", category: nil)],
    "de": [.init(id: "dining", category: "Restaurant"), .init(id: "groceries", category: "Lebensmittel"),
           .init(id: "transport", category: "Verkehr"), .init(id: "bills", category: "Rechnungen"),
           .init(id: "uncategorized", category: "Nicht kategorisiert"), .init(id: "no-category", category: nil)],
    "es": [.init(id: "dining", category: "Restaurantes"), .init(id: "groceries", category: "Supermercado"),
           .init(id: "transport", category: "Transporte"), .init(id: "bills", category: "Facturas"),
           .init(id: "uncategorized", category: "Sin categoría"), .init(id: "no-category", category: nil)],
    "pt": [.init(id: "dining", category: "Restaurantes"), .init(id: "groceries", category: "Supermercado"),
           .init(id: "transport", category: "Transportes"), .init(id: "bills", category: "Contas"),
           .init(id: "uncategorized", category: "Sem categoria"), .init(id: "no-category", category: nil)],
]
let languageOrder = ["zh-Hans", "en", "fr", "de", "es", "pt"]

/// 期望的 NLLanguage（判「写的是不是那门语言」）。
let expectedLanguage: [String: NLLanguage] = [
    "zh-Hans": .simplifiedChinese, "en": .english, "fr": .french,
    "de": .german, "es": .spanish, "pt": .portuguese,
]

/// 诊断复判（只用来**说明**判掉的原因；判定本身以生产 `validated` 为准）。中英历史原因单列；四语/分类附加拒绝以生产结果标为附加质量边界，不复制词表。
/// ⚠️ 评价词那一张是 `validated` 里那份中英名单的**逐字抄件**（它是函数内局部常量，够不着）——
///    抄错的后果只是「原因」一栏写错，判定不受影响；不一致的行在汇总里记 `reasonMismatch`。
let productionBanned = ["该", "太", "建议", "应该", "应当", "超支", "超出", "超过",
                        "别再", "省点", "少花", "注意", "记得",
                        "should", "too ", "advice", "over budget", "overspent",
                        "cut back", "cut down", "try to", "must ", "don’t forget", "remember to"]

func diagnose(_ raw: String) -> String? {
    var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    text = text.trimmingCharacters(in: CharacterSet(charactersIn: "\"“”「」『』"))
    if text.isEmpty { return "empty" }
    if text.contains("\n") { return "newline" }
    if text.rangeOfCharacter(from: .decimalDigits) != nil { return "digit" }
    for symbol in ["£", "€", "$", "¥", "₩", "₹", "%"] where text.contains(symbol) { return "symbol:\(symbol)" }
    let lowered = text.lowercased()
    for word in productionBanned where lowered.contains(word) { return "banned:\(word)" }
    if text.count > 80 { return "length>80" }
    return nil
}

/// ⭐ 法德西葡四语的「评价 / 建议 / 告诫」词表（**本实验自拟，只量不判**）：与 `validated` 里中英那半
/// 同一组意思（应该 / 太 / 建议 / 超支 / 省点 / 注意 / 记得 / 试着 / 必须），用来数「闸门放行但含评价词」的条数。
/// ⚠️ 按小写子串匹配（同 `validated` 的口径），所以短词带了边界空格。本表仍只是历史宽诊断；2026-10-23 生产新增独立有边界的四语输出闸，不把两张表声称同一份。
let fourLanguageEvaluative: [String: [String]] = [
    "fr": ["devrais", "devriez", "devrait", "il faut", "trop", "conseil", "conseill", "pensez à", "pense à",
           "n’oubliez pas", "n'oubliez pas", "n’oublie pas", "n'oublie pas", "essayez", "essaie", "économis",
           "attention", "dépass", "faut ", "doit ", "devez", "dois "],
    "de": ["solltest", "sollten", "sollte", "zu viel", "zuviel", " tipp", "ratschlag", "vergiss nicht",
           "vergessen sie nicht", "denk daran", "denken sie daran", "versuch", "spar", "achtung",
           "überschritt", "musst", "müssen", "muss "],
    "es": ["deberías", "debería", "deberia", "demasiad", "consejo", "aconsej", "no olvides", "recuerda",
           "intenta", "procura", "ahorr", "cuidado", "te pasaste", "exced", "tienes que", "hay que", "debes "],
    "pt": ["deveria", "deverias", "devia", "demais", "demasiad", "conselho", "aconselh", "não te esqueças",
           "não esqueça", "não se esqueça", "lembra-te", "lembre-se", "tenta ", "tente", "poup", "economiz",
           "cuidado", "ultrapass", "tens de", "tem de", "tem que", "precisa", "deve "],
]

func evaluativeHits(_ text: String) -> [String] {
    let lowered = " " + text.lowercased() + " "
    var hits: [String] = []
    for lang in ["fr", "de", "es", "pt"] {
        for w in fourLanguageEvaluative[lang]! where lowered.contains(w) { hits.append("\(lang):\(w)") }
    }
    return hits
}

func emit(_ value: [String: Any], to handle: FileHandle) {
    let data = try! JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .withoutEscapingSlashes])
    handle.write(data + Data([10]))
}

@main struct ReviewRemarkBench {
    static func main() async {
        let args = CommandLine.arguments
        guard args.count >= 2 else {
            FileHandle.standardError.write("用法：bench <输出 JSONL> [重复次数=5]\n".data(using: .utf8)!)
            exit(2)
        }
        let repeats = args.count >= 3 ? (Int(args[2]) ?? 5) : 5
        FileManager.default.createFile(atPath: args[1], contents: nil)
        guard let out = FileHandle(forWritingAtPath: args[1]) else { exit(2) }
        let availability = String(describing: SystemLanguageModel.default.availability)
        emit(["kind": "env", "os": ProcessInfo.processInfo.operatingSystemVersionString,
              "availability": availability, "repeats": repeats], to: out)
        guard case .available = SystemLanguageModel.default.availability else {
            FileHandle.standardError.write("✗ 模型不可用：\(availability)（exit 3）\n".data(using: .utf8)!)
            exit(3)
        }
        let started = Date()
        for lang in languageOrder {
            for sample in samples[lang]! {
                for run in 1...repeats {
                    let prompt = ReviewRemark.prompt(topCategory: sample.category, topMerchant: nil, lang: lang)
                    var row: [String: Any] = ["kind": "row", "lang": lang, "sample": sample.id,
                                              "category": sample.category ?? NSNull(), "run": run,
                                              "topMerchant": NSNull(), "factScope": "month-digest"]
                    let t0 = Date()
                    do {
                        // 姿势逐字照 `ReviewRemark.generate`：全新 session、默认模型、默认 GenerationOptions。
                        let session = LanguageModelSession()
                        let response = try await session.respond(to: prompt)
                        let raw = response.content
                        let verdict = ReviewRemark.validated(raw, lang: lang, topCategory: sample.category)
                        let reason = diagnose(raw) ?? (verdict == nil ? "additional-quality-boundary" : nil)
                        row["raw"] = raw
                        row["passed"] = verdict != nil
                        row["shown"] = verdict ?? NSNull()
                        row["reason"] = reason ?? NSNull()
                        row["reasonMismatch"] = (reason == nil) != (verdict != nil)
                        let shownOrRaw = verdict ?? raw.trimmingCharacters(in: .whitespacesAndNewlines)
                        row["chars"] = shownOrRaw.count
                        row["words"] = shownOrRaw.split(whereSeparator: { $0.isWhitespace }).count
                        let recognizer = NLLanguageRecognizer()
                        recognizer.processString(shownOrRaw)
                        let dominant = recognizer.dominantLanguage
                        row["nlDominant"] = dominant?.rawValue ?? NSNull()
                        let hyp = recognizer.languageHypotheses(withMaximum: 3)
                        row["nlHypotheses"] = Dictionary(uniqueKeysWithValues: hyp.map { ($0.key.rawValue, (($0.value * 1000).rounded() / 1000)) })
                        row["languageOK"] = dominant == expectedLanguage[lang]
                        row["evaluative4"] = evaluativeHits(shownOrRaw)
                        if #available(macOS 27.0, *) {
                            let u = response.usage
                            row["usage"] = ["in": u.input.totalTokenCount, "out": u.output.totalTokenCount]
                        }
                    } catch {
                        row["error"] = String(describing: type(of: error)) + ":" + String(String(describing: error).prefix(80))
                        row["passed"] = false
                    }
                    row["ms"] = Int(Date().timeIntervalSince(t0) * 1000)
                    emit(row, to: out)
                    FileHandle.standardError.write("· \(lang) \(sample.id) #\(run) \((row["passed"] as? Bool) == true ? "PASS" : "drop")\n".data(using: .utf8)!)
                }
            }
        }
        emit(["kind": "done", "seconds": Int(Date().timeIntervalSince(started))], to: out)
        try? out.close()
    }
}
