//
//  V7JSON.swift
//  finance · v7 数据层（P0-C1）
//
//  新表里那几格 JSON 字符串（`totalsJSON` / `linesJSON` / `entityIDsJSON` / `awardIDsJSON`）的编解码。
//  键排序 + 不转义斜杠，同一份数据永远编出同一串（测试与导出对拍都靠它）。
//  解不开的串读成 nil —— 调用方给空数组，⛔ 不崩。
//

import Foundation

enum V7JSON {
    static func encode<T: Encodable>(_ value: T) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(value),
              let text = String(data: data, encoding: .utf8) else { return "[]" }
        return text
    }

    static func decode<T: Decodable>(_ type: T.Type, from text: String?) -> T? {
        guard let text, let data = text.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}
