import Foundation
import Testing
@testable import finance

/// 独立 API 读者；需要在 26 / 27 的实际 Foundation runtime 上运行。
struct ICURegexMigrationTests {
    @Test func optionalAlternationAndDenialEntrypointsUseICU() {
        let pattern = #"^(?:(?:a|cd?)\s*,?\s+)?b$"#
        #expect("a b".icuRange(of: pattern, options: .regularExpression) != nil)
        #expect(AssistantCapabilityMatcher.regexHit(pattern, "a b"))
        #expect(AssistantRouterRules.icuHit(pattern, "a b"))
        #expect("a x".icuRange(of: pattern, options: .regularExpression) == nil)
    }

    @Test(arguments: ["一", "二", "十", "百", "千", "万", "零", "〇", "壹", "５", "٣", "३", "7"])
    func oldSwiftNumberAcceptanceSurvives(_ digit: String) {
        #expect(digit.icuRange(of: #"^\d$"#, options: .regularExpression) != nil)
        #expect(digit.icuRange(of: #"^[\d.,]$"#, options: .regularExpression) != nil)
        #expect(digit.icuRange(of: #"^\D$"#, options: .regularExpression) == nil)
        let native = try? NSRegularExpression(pattern: #"^\d$"#)
        let nativeHit = native?.firstMatch(in: digit, range: NSRange(digit.startIndex..., in: digit)) != nil
        #expect((digit.icuRange(of: #"^\d$"#, options: .regularExpression, numbers: .icuDecimal) != nil) == nativeHit)
    }

    @Test func numericBoundariesAndProductionGuardsKeepTheirMeaning() {
        #expect(AssistantRouterRules.hasCentsShape("三.五"))
        #expect(AssistantRouterRules.hasCentsShape("٣.٥"))
        #expect(!AssistantRouterRules.hasShortLogShape("我三十了"))
        #expect(LedgerQueryRules.numberBoundCurrencyOccurs(for: "USD", in: "三百刀"))
        #expect(LedgerQueryRules.numberBoundCurrencyOccurs(for: "USD", in: "٣刀"))
        #expect("一a".icuRange(of: #"^\D"#, options: .regularExpression) == nil)
        #expect("a一".icuRange(of: #"^[^\d]"#, options: .regularExpression) != nil)
        #expect("一".icuRange(of: #"^[^\d]$"#, options: .regularExpression) == nil)
    }

    @Test func replacementPreservesCaptureTemplatesAndLiteralEscapes() {
        let source = "👩🏽‍💻 一, ５, ٣, ३, 7"
        let replaced = source.icuReplacingOccurrences(of: #"(\d)"#, with: "<$1>", options: .regularExpression)
        #expect(replaced == "👩🏽‍💻 <一>, <５>, <٣>, <३>, <7>")
        #expect(#"\d 一"#.icuReplacingOccurrences(of: #"\\d"#, with: "literal", options: .regularExpression) == "literal 一")
        #expect("D".icuReplacingOccurrences(of: "(d)", with: "$1-$0", options: [.regularExpression, .caseInsensitive]) == "D-D")
        #expect("abc".icuReplacingOccurrences(of: "[", with: "x", options: .regularExpression) == "abc")
    }

    @Test func searchAndReplacementRespectRangesAndUnicodeIndices() {
        let source = "👩🏽‍💻 é 一二 end 一"
        let first = source.firstIndex(of: "一")!
        let afterPair = source.index(first, offsetBy: 2)
        let search = first..<afterPair
        let hit = source.icuRange(of: #"\d+"#, options: .regularExpression, range: search)
        #expect(hit == search)
        if let hit {
            #expect(String(source[hit]) == "一二")
            #expect(NSRange(hit, in: source) == NSRange(search, in: source))
        }
        #expect(source.icuReplacingOccurrences(of: #"(\d+)"#, with: "[$1]", options: .regularExpression,
                                               range: search) == "👩🏽‍💻 é [一二] end 一")
        #expect(source.icuRange(of: "end", options: .regularExpression, range: search) == nil)
        #expect("before TARGET after".icuRange(of: "target", options: [.regularExpression, .caseInsensitive]) != nil)
    }

    @Test func nonRegexOptionsAndRangesStillUseFoundationString() {
        let source = "é café CAFE"
        let options: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .backwards]
        #expect(source.icuRange(of: "cafe", options: options) == source.range(of: "cafe", options: options))
        let search = source.startIndex..<source.index(source.startIndex, offsetBy: 6)
        #expect(source.icuRange(of: "CAFE", options: options, range: search) == source.range(of: "CAFE", options: options, range: search))
        #expect(source.icuReplacingOccurrences(of: "CAFE", with: "x", options: options, range: search)
                == source.replacingOccurrences(of: "CAFE", with: "x", options: options, range: search))
    }

    @Test("数字兼容：单标量与原 API 逐一对拍；带组合符的字素簇钉 ICU 的标量口径（U-4）",
          arguments: ["一", "５", "٣", "३", "7", "Ⅷ", "²", "½", "1\u{fe0f}\u{20e3}", "一\u{301}"])
    func digitCompatibilityMatchesOldAPIOnActualRuntime(_ text: String) {
        let patterns = [#"\d"#, #"^\d$"#, #"[\d.,]+"#, #"[^\d]+"#, #"\D"#]
        let scalars = text.unicodeScalars
        guard scalars.count > 1 else {
            // 单标量输入：在两套 runtime 上直接与原 API 对拍（迁移承诺的「旧数字语义」）。
            for pattern in patterns {
                let expected = text.range(of: pattern, options: .regularExpression)
                let actual = text.icuRange(of: pattern, options: .regularExpression)
                if actual != expected {
                    Issue.record("数字兼容范围不同：\(text.debugDescription) / \(pattern)；旧 \(String(describing: expected)) / ICU \(String(describing: actual))")
                }
            }
            return
        }
        // ⭐ U-4（主会话 2026-10-31，v30）：数字后面带组合符 / 变体选择符的字素簇（1️⃣ = 1 + U+FE0F + U+20E3、一 + U+0301）。
        //   iOS 27.0 runtime 上旧 String 正则按**字素簇**匹配（\d 吃下整个 1️⃣、^\d$ 命中），ICU（`ICURegex`）按**标量**匹配
        //   （只认那个数字标量）—— 两边范围不同是已登记的差异，⛔ 不改生产代码：金额候选本来就走原生 NSRegularExpression（迁移前也是 ICU），
        //   打字句里出现这类字素簇极少。这里改钉 ICU 自己的标量口径，任何一个 runtime 上都应成立。
        let afterBase = scalars.index(after: scalars.startIndex)
        let afterSecond = scalars.index(after: afterBase)
        let base: Range<String.Index> = text.startIndex..<afterBase
        let expected: [String: Range<String.Index>?] = [
            #"\d"#: base, #"^\d$"#: nil, #"[\d.,]+"#: base,
            #"[^\d]+"#: afterBase..<text.endIndex, #"\D"#: afterBase..<afterSecond,
        ]
        for pattern in patterns {
            let actual = text.icuRange(of: pattern, options: .regularExpression)
            if actual != expected[pattern] ?? nil {
                Issue.record("ICU 标量口径不符：\(text.debugDescription) / \(pattern)；期望 \(String(describing: expected[pattern] ?? nil)) / ICU \(String(describing: actual))")
            }
        }
    }
}
