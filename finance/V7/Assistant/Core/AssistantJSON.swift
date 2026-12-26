//
//  AssistantJSON.swift
//  finance · v7 AI 接口批 · 地基（契约 docs/v7/ai/AI-CONTRACTS.md §2.1；归属：总控）
//
//  工具层通用的 JSON 值：工具的入参、返回、发给模型的消息块、评测出口都用它。
//  · 不用 `[String: Any]`：它不 Sendable、不 Hashable，也写不出稳定的字节。
//  · `rendered()` 是**规范写法**：对象的键按字典序、没有空白、数字不带多余的小数位。同一个值永远渲染成同一串字节 ——
//    规格 §7.4 要求工具定义和静态规则对所有用户逐字节相同才吃得到缓存；返回给模型的结果用同一种写法，字符上限才好数。
//  · 数字：整数值写成整数（1180 而不是 1180.0）；其余四舍五入到 4 位小数再去掉结尾的 0（73.80000000000001 → 73.8）。
//    金额本身的取整（按币种的最小单位）是调用方的事，不在这里。
//  · ⚠️ 读进来的数字（`parse`：模型写的 `tool_use.input`、上游回复的整条 message）**值不能被改**（FX-A · R3-05）：
//    上面那条四舍五入只给 App 自己拼的 `.number` 用。解析时，凡是规范写法会改掉它的值的数（多于 4 位小数、科学计数的小数、
//    超过 2^53 的整数、Double 装不下的高精度小数）存成 `.verbatimNumber(十进制原文)`，渲染时原样写回；
//    规范写法不改值的（整数、≤ 4 位小数）照旧是 `.number`，字节与改之前逐字节相同。
//    两种数字之间按数值比相等（`== / hash` 手写，见文件末尾），取值（`doubleValue` / `intValue`）两种都认。
//

import Foundation

enum AssistantJSON: Hashable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([AssistantJSON])
    case object([String: AssistantJSON])
    /// 读进来的、规范写法会改掉它的值的数：存十进制原文（一定是合法的 JSON 数字），渲染时原样写回（FX-A · R3-05，见文件头）。
    /// ⛔ App 自己拼东西别用它（用 `.number`，好让 37.300000000000004 这种浮点尾巴被收干净）。
    case verbatimNumber(String)
}

// MARK: - 字面量

extension AssistantJSON: ExpressibleByNilLiteral, ExpressibleByBooleanLiteral, ExpressibleByIntegerLiteral,
                         ExpressibleByFloatLiteral, ExpressibleByStringLiteral, ExpressibleByArrayLiteral,
                         ExpressibleByDictionaryLiteral {
    init(nilLiteral: ()) { self = .null }
    init(booleanLiteral value: Bool) { self = .bool(value) }
    init(integerLiteral value: Int) { self = .number(Double(value)) }
    init(floatLiteral value: Double) { self = .number(value) }
    init(stringLiteral value: String) { self = .string(value) }
    init(arrayLiteral elements: AssistantJSON...) { self = .array(elements) }
    init(dictionaryLiteral elements: (String, AssistantJSON)...) {
        self = .object(Dictionary(elements, uniquingKeysWith: { _, last in last }))
    }
}

// MARK: - 取值

extension AssistantJSON {

    var isNull: Bool { if case .null = self { return true }; return false }
    var stringValue: String? { if case .string(let s) = self { return s }; return nil }
    var doubleValue: Double? {
        switch self {
        case .number(let n): return n
        case .verbatimNumber(let text): return Double(text)
        default: return nil
        }
    }
    var boolValue: Bool? { if case .bool(let b) = self { return b }; return nil }
    var arrayValue: [AssistantJSON]? { if case .array(let a) = self { return a }; return nil }
    var objectValue: [String: AssistantJSON]? { if case .object(let o) = self { return o }; return nil }

    /// 整数值（1.0 算，1.5 不算；模型有时把整数写成 3.0）。
    var intValue: Int? {
        guard let n = doubleValue, n.isFinite, n == n.rounded(), abs(n) < 1e15 else { return nil }
        return Int(n)
    }

    /// 对象里的一格；不是对象或没有这一格 ⇒ nil（显式的 null 也当没有）。
    subscript(key: String) -> AssistantJSON? {
        guard case .object(let o) = self, let v = o[key], !v.isNull else { return nil }
        return v
    }

    /// 对象里有哪些键（不是对象 ⇒ 空）。工具用它查「给了契约里没有的参数」。
    var keys: Set<String> {
        guard case .object(let o) = self else { return [] }
        return Set(o.keys)
    }

    /// 造一个对象，nil 的格不进（规格 §7.3：不出 null、空串、空数组）。
    static func compact(_ pairs: [(String, AssistantJSON?)]) -> AssistantJSON {
        var out: [String: AssistantJSON] = [:]
        for (key, value) in pairs {
            guard let value else { continue }
            switch value {
            case .null: continue
            case .string(let s) where s.isEmpty: continue
            case .array(let a) where a.isEmpty: continue
            default: out[key] = value
            }
        }
        return .object(out)
    }
}

// MARK: - 读 / 写

extension AssistantJSON {

    enum ParseError: Error, Equatable { case notJSON }

    /// 从 JSON 文本读（工具入参、模型回来的消息、打包的资源）。
    static func parse(_ data: Data) throws -> AssistantJSON {
        guard let any = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
            throw ParseError.notJSON
        }
        return AssistantJSON(any: any)
    }

    static func parse(_ text: String) throws -> AssistantJSON {
        try parse(Data(text.utf8))
    }

    /// `JSONSerialization` 给出来的对象 → 值。认不得的类型当 null。
    init(any: Any) {
        switch any {
        case is NSNull:
            self = .null
        case let n as NSNumber:
            // NSNumber 分不清 true 和 1：看它是不是 CFBoolean。
            if CFGetTypeID(n) == CFBooleanGetTypeID() { self = .bool(n.boolValue) } else { self = AssistantJSON.parsedNumber(n) }
        case let s as String:
            self = .string(s)
        case let a as [Any]:
            self = .array(a.map(AssistantJSON.init(any:)))
        case let o as [String: Any]:
            self = .object(o.mapValues(AssistantJSON.init(any:)))
        default:
            self = .null
        }
    }

    /// 规范写法（见文件头）。返回给模型、拼请求体、数字符上限都用它。
    func rendered() -> String {
        var out = ""
        write(into: &out)
        return out
    }

    /// 规范写法的 UTF-8。
    func renderedData() -> Data { Data(rendered().utf8) }

    /// 规范写法有多少个字符（规格每个接口的「上限约 N 字符」数的就是它）。
    var renderedCount: Int { rendered().count }

    private func write(into out: inout String) {
        switch self {
        case .null: out += "null"
        case .bool(let b): out += b ? "true" : "false"
        case .number(let n): out += AssistantJSON.numberText(n)
        case .verbatimNumber(let text): out += text
        case .string(let s): AssistantJSON.writeString(s, into: &out)
        case .array(let a):
            out += "["
            for (i, v) in a.enumerated() {
                if i > 0 { out += "," }
                v.write(into: &out)
            }
            out += "]"
        case .object(let o):
            out += "{"
            for (i, key) in o.keys.sorted().enumerated() {
                if i > 0 { out += "," }
                AssistantJSON.writeString(key, into: &out)
                out += ":"
                o[key]?.write(into: &out)
            }
            out += "}"
        }
    }

    /// 数字的规范写法：整数值写整数；其余到 4 位小数、去掉结尾的 0；非有限值写 null（JSON 里没有 NaN）。
    static func numberText(_ n: Double) -> String {
        guard n.isFinite else { return "null" }
        if n == n.rounded(), abs(n) < 1e15 { return String(Int64(n)) }
        var text = String(format: "%.4f", locale: Locale(identifier: "en_US_POSIX"), n)
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text == "-0" ? "0" : text
    }

    /// 解析出来的一个数（FX-A · R3-05）：规范写法写出来的值与原数相同 ⇒ `.number`（字节照旧）；否则 ⇒ `.verbatimNumber(原文)`。
    /// 「原文」怎么取（`JSONSerialization` 本机实测，macOS 27 / Xcode 27）：整数 → `NSNumber.stringValue`（`9007199254740993` 原样）；
    /// Double 装不下的高精度小数，`JSONSerialization` 给的是 `NSDecimalNumber` → `stringValue`（逐位原样）；
    /// 其余双精度 → Swift 的最短往返写法（`"\(Double)"`：`0.123456`、`1.5e-07`），解析回来就是同一个 Double。
    /// ⚠️ `NSNumber.stringValue` 对双精度只给 15 位有效数字（`37.300000000000004` → `37.3`，值变了），所以双精度不用它。
    static func parsedNumber(_ n: NSNumber) -> AssistantJSON {
        let d = n.doubleValue
        let exact: String
        if n is NSDecimalNumber {
            exact = n.stringValue
        } else {
            switch String(cString: n.objCType) {
            case "d", "f": exact = d.isFinite ? "\(d)" : "null"
            default: exact = n.stringValue                       // 各种整数类型
            }
        }
        let canonical = numberText(d)
        if let a = Decimal(string: canonical, locale: Locale(identifier: "en_US_POSIX")),
           let b = Decimal(string: exact, locale: Locale(identifier: "en_US_POSIX")), a == b {
            return .number(d)
        }
        return d.isFinite ? .verbatimNumber(exact) : .null
    }

    private static func writeString(_ s: String, into out: inout String) {
        out += "\""
        for scalar in s.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default:
                if scalar.value < 0x20 {
                    out += String(format: "\\u%04x", scalar.value)
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        out += "\""
    }
}


// MARK: - 相等（两种数字按数值比）

extension AssistantJSON {

    /// 数字的数值（两种写法都给；不是数字 = nil）。
    private var numericValue: Double? {
        switch self {
        case .number(let n): return n
        case .verbatimNumber(let text): return Double(text)
        default: return nil
        }
    }

    static func == (lhs: AssistantJSON, rhs: AssistantJSON) -> Bool {
        switch (lhs, rhs) {
        case (.null, .null): return true
        case (.bool(let a), .bool(let b)): return a == b
        case (.string(let a), .string(let b)): return a == b
        case (.array(let a), .array(let b)): return a == b
        case (.object(let a), .object(let b)): return a == b
        case (.number, _), (.verbatimNumber, _):
            guard let a = lhs.numericValue, let b = rhs.numericValue else { return false }
            return a == b
        default: return false
        }
    }

    func hash(into hasher: inout Hasher) {
        switch self {
        case .null: hasher.combine(0)
        case .bool(let b): hasher.combine(1); hasher.combine(b)
        case .number, .verbatimNumber: hasher.combine(2); hasher.combine(numericValue ?? 0)
        case .string(let s): hasher.combine(3); hasher.combine(s)
        case .array(let a): hasher.combine(4); hasher.combine(a)
        case .object(let o): hasher.combine(5); hasher.combine(o)
        }
    }
}
