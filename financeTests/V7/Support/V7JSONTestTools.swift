//
//  V7JSONTestTools.swift
//  financeTests · v7 —— 造「旧格式」JSON 的小工具（R3 修轮加）
//
//  R3（2026-11-09）给 `Transaction` 加了 `billID` / `taxNote`，小票快照（`TransactionSnapshot`）跟着多了两个键。
//  这之前记下的撤销载荷（`ChangeRecord.payload`）和导出的 JSON 备份没有这两个键 —— 测试照今天的编码删掉它们来造旧格式，
//  验「旧的照样解得开」（E5 HistoryUndoTests、E6 ExportEngineTests 在用）。
//

import Foundation

/// 删掉 JSON 里（任意深度的）这些键，别的原样。
func v7StrippingJSONKeys(_ keys: Set<String>, from data: Data) throws -> Data {
    func strip(_ value: Any) -> Any {
        if let dict = value as? [String: Any] {
            var out: [String: Any] = [:]
            for (k, v) in dict where !keys.contains(k) { out[k] = strip(v) }
            return out
        }
        if let array = value as? [Any] { return array.map(strip) }
        return value
    }
    return try JSONSerialization.data(withJSONObject: strip(try JSONSerialization.jsonObject(with: data)))
}
