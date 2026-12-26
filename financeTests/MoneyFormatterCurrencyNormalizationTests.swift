import Foundation
import Testing
@testable import finance

struct MoneyFormatterCurrencyNormalizationTests {
    @Test("币种码去首尾空白并大写：工厂输出与最小单位规范化一致")
    func factoryNormalizesCurrencyCode() {
        for localeID in ["en_GB", "de_DE", "fr_FR", "sv_SE", "en_PT"] {
            let locale = Locale(identifier: localeID)
            for code in ["GBP", "JPY", "KWD"] {
                let canonical = MoneyFormatter.makeFormatter(code: code, locale: locale)
                for variant in [code.lowercased(), " \(code)\n", "\t\(code.lowercased()) "] {
                    let formatted = MoneyFormatter.makeFormatter(code: variant, locale: locale)
                    #expect(formatted.currencyCode == canonical.currencyCode)
                    #expect(formatted.maximumFractionDigits == MoneyRounding.minorUnits(variant))
                    for value in [1_234.567, -1_234.567, 0.0, -0.0] {
                        #expect(MoneyFormatter.string(value, code: variant, using: formatted)
                            == MoneyFormatter.string(value, code: code, using: canonical))
                        #expect(MoneyFormatter.signedString(value, code: variant, using: formatted)
                            == MoneyFormatter.signedString(value, code: code, using: canonical))
                    }
                }
            }
        }
    }

    @Test("缓存按规范化币种取同一个格式化器，地区仍独立")
    func cacheUsesNormalizedCode() {
        for localeID in ["en_GB", "sv_SE", "de_DE"] {
            let region = Locale(identifier: localeID)
            let canonical = MoneyFormatter.formatter(for: "GBP", region: region)
            #expect(MoneyFormatter.formatter(for: " GBP\n", region: region) === canonical)
            #expect(MoneyFormatter.formatter(for: "gbp", region: region) === canonical)
        }
        #expect(MoneyFormatter.formatter(for: "GBP", region: Locale(identifier: "en_GB"))
            !== MoneyFormatter.formatter(for: "GBP", region: Locale(identifier: "de_DE")))
    }

    @Test("空码及纯空白仍是无虚构币种的decimal，负数和零格式不变")
    func emptyCodesRemainDecimal() {
        for localeID in ["en_GB", "de_DE", "en_PT"] {
            let region = Locale(identifier: localeID)
            let empty = MoneyFormatter.makeFormatter(code: "", locale: region)
            for variant in [" ", "\n\t"] {
                let formatter = MoneyFormatter.makeFormatter(code: variant, locale: region)
                #expect(formatter.numberStyle == .decimal)
                #expect(MoneyFormatter.formatter(for: variant, region: region)
                    === MoneyFormatter.formatter(for: "", region: region))
                for value in [1_234.5, -1_234.5, 0.0, -0.0] {
                    #expect(MoneyFormatter.string(value, code: variant, using: formatter)
                        == MoneyFormatter.string(value, code: "", using: empty))
                }
            }
        }
    }
}
