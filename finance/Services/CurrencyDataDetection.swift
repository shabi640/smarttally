//
//  CurrencyDataDetection.swift
//  finance
//
//  §0.10 一期：Apple `DataDetection.DataDetector` 作为币种判定的**第二证据通道**。
//
//  为什么单独一个文件：`DraftAudit.swift` 的头部承诺「刻意只依赖 Foundation、
//  纯同步、Mac 离线全量单测」，而 `dataDetectorMatches` 是 async AsyncSequence。
//  所以检测桥接住在这里，在 SmartLedgerImageIntent / PhotoBackfill 的 async 上下文里跑，
//  结果以 `[String]` 票的形式传进 `DraftAudit.decideCurrency` / `audit`
//  （带默认值 nil 的新参数，老调用点与全部既有单测一字不动）。
//
//  API 已对 iPhoneOS26.5.sdk 逐行核实（DataDetection.swiftinterface:21/86-90/129）：
//  `MatchType.moneyAmount` / `SemanticDetails.MoneyAmount { currency: Locale.Currency }` /
//  `StringProtocol.dataDetectorMatches(_:options:)`，iOS 26.0+，恰好等于部署目标。
//
//  实测边界（2026-08-09 Mac 探针，scratchpad ddtest，可按 OPTIMIZATION.md §0.10 复建）：
//    · 假名上下文 ¥→JPY、中文上下文 ¥→CNY、全角 ￥→CNY（手工表盲区，Apple 补位）；
//    · HK$→HKD 单票（不会拆出 USD）；`50.00 GBP` 这类 ISO 码也认；
//    · NT$ / A$ / JP¥ / Kč **零匹配** —— 手工 currencySymbolMap 一个不能删；
//    · 真·无符号小票（香港 711.5、支付宝 -15.00、荷兰 14,21）全部零匹配 ——
//      「零票」不等于「符号被误读」，触发疑点还需要字母紧贴金额的签名。
//

import Foundation
import DataDetection

extension DraftAudit {

    /// 对 OCR 文本跑 `.moneyAmount` 检测，返回判出的币种 ISO 码（保序去重）。
    /// 返回 `[]` = 跑了但全文零 money 匹配 —— 这个信息本身是证据
    /// （「有金额无币种」触发器的必要条件），调用方要原样传给 `audit`，别折叠成 nil。
    static func appleCurrencyVotes(in text: String) async -> [String] {
        var out: [String] = []
        for await match in text.dataDetectorMatches(.moneyAmount) {
            if case let .moneyAmount(money) = match.details {
                let iso = money.currency.identifier.uppercased()
                if !out.contains(iso) { out.append(iso) }
            }
        }
        return out
    }
}
