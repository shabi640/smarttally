//
//  DuoProbeJSON.swift
//  finance · iPhone Duo 探针的记录格式（D0，⛔ 只在调试构建里；入口与用法见 DuoProbe.swift 文件头）
//
//  一个能比较、键有先后的 JSON 值：探针拿它拼快照，「和上一条比变没变」直接比渲染出来的文字（键顺序固定，所以文字相同 = 内容相同）。
//  数字写成最多 3 位小数（点数常见 465.667 这种），整数不带小数点。
//

#if DEBUG
import CoreGraphics
import SwiftUI
import UIKit

struct DuoField: Equatable {
    let key: String
    let value: DuoJSON
}

indirect enum DuoJSON: Equatable {
    case null
    case bool(Bool)
    case num(Double)
    case str(String)
    case arr([DuoJSON])
    case obj([DuoField])

    static func object(_ pairs: [(String, DuoJSON)]) -> DuoJSON { .obj(pairs.map { DuoField(key: $0.0, value: $0.1) }) }
    static func num(_ v: CGFloat) -> DuoJSON { .num(Double(v)) }
    static func int(_ v: Int) -> DuoJSON { .num(Double(v)) }

    static func size(_ s: CGSize) -> DuoJSON { .object([("w", .num(s.width)), ("h", .num(s.height))]) }
    static func rect(_ r: CGRect) -> DuoJSON {
        guard r.isNull == false, r.isInfinite == false else { return .null }
        return .object([("x", .num(r.minX)), ("y", .num(r.minY)), ("w", .num(r.width)), ("h", .num(r.height))])
    }
    static func insets(_ e: UIEdgeInsets) -> DuoJSON {
        .object([("top", .num(e.top)), ("left", .num(e.left)), ("bottom", .num(e.bottom)), ("right", .num(e.right))])
    }
    static func insets(_ e: EdgeInsets) -> DuoJSON {
        .object([("top", .num(e.top)), ("leading", .num(e.leading)), ("bottom", .num(e.bottom)), ("trailing", .num(e.trailing))])
    }

    /// 紧凑的一行 JSON（键按给定顺序）。
    var rendered: String {
        switch self {
        case .null: return "null"
        case .bool(let b): return b ? "true" : "false"
        case .num(let d): return Self.format(d)
        case .str(let s): return Self.quote(s)
        case .arr(let a): return "[" + a.map(\.rendered).joined(separator: ",") + "]"
        case .obj(let fs): return "{" + fs.map { Self.quote($0.key) + ":" + $0.value.rendered }.joined(separator: ",") + "}"
        }
    }

    /// 屏上看的：每个叶子一行「a.b.c = 值」。
    func lines(prefix: String = "") -> [String] {
        switch self {
        case .obj(let fs):
            if fs.isEmpty { return [prefix + " = {}"] }
            return fs.flatMap { $0.value.lines(prefix: prefix.isEmpty ? $0.key : prefix + "." + $0.key) }
        case .arr(let a):
            if a.isEmpty { return [prefix + " = []"] }
            return a.enumerated().flatMap { $0.element.lines(prefix: prefix + "[\($0.offset)]") }
        default:
            return [prefix + " = " + rendered]
        }
    }

    private static func format(_ d: Double) -> String {
        guard d.isFinite else { return "null" }
        if d == d.rounded(), abs(d) < 1e15 { return String(Int64(d)) }
        var s = String(format: "%.3f", d)
        while s.hasSuffix("0") { s.removeLast() }
        if s.hasSuffix(".") { s.removeLast() }
        return s
    }

    private static func quote(_ s: String) -> String {
        var out = "\""
        for u in s.unicodeScalars {
            switch u {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default:
                if u.value < 0x20 { out += String(format: "\\u%04x", u.value) } else { out.unicodeScalars.append(u) }
            }
        }
        return out + "\""
    }
}
#endif
