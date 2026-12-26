//
//  AmountFieldTextTests.swift
//  financeTests
//
//  钉住**金额输入框那一档**的写与读（`Services/AmountFieldText.swift`）。
//
//  ⭐ 修的相（2026-08-15 轮 19 VF4，A8 体验复走实拍）：
//  ＋ 记一笔 → 点「常用」里的 Tesco 胶囊 → 胶囊底下那行印「上次 **£62,40**」，
//  正上方那个大字金额框里预填的是「**£62.40**」—— 同一屏、同一笔钱、两种小数点。
//
//  这个文件的三组断言分别防三件事：
//  ① **写**：小数点跟设备地区、位数跟币种最小单位、绝不带千分位；
//  ② **读**：接受面**只许变宽**（以前存得下的输入，现在必须解析成同一个数）；
//  ③ **往返**：`parse(text(v)) == v` —— 预填出来的那串字，用户一个键都不按也要存得回去。
//     ⛔ ③ 是这一族最容易漂的一条：写那半本地化了、读那半没跟上，
//        就是一个打得进去却按不动保存的输入框。
//
//  纯 Foundation，不碰 SwiftUI / SwiftData。
//

import Testing
import Foundation
@testable import finance

struct AmountFieldTextTests {

    private static let en = Locale(identifier: "en_GB")   // 小数点 `.`，千分位 `,`
    private static let de = Locale(identifier: "de_DE")   // 小数点 `,`，千分位 `.`
    private static let ar = Locale(identifier: "ar_EG")   // 小数点 `٫`（既不是 . 也不是 ,）

    // MARK: ① 写

    @Test("小数点跟设备地区：英区 62.40 / 德区 62,40")
    func textFollowsDeviceDecimalSeparator() {
        #expect(AmountFieldText.text(62.40, code: "GBP", locale: Self.en) == "62.40")
        #expect(AmountFieldText.text(62.40, code: "EUR", locale: Self.de) == "62,40")
    }

    @Test("⚠️ 位数跟**币种最小单位**，不是恒两位：JPY 0 位 / KWD 3 位")
    func textUsesCurrencyMinorUnits() {
        #expect(AmountFieldText.text(1234, code: "JPY", locale: Self.en) == "1234")
        #expect(AmountFieldText.text(12.345, code: "KWD", locale: Self.en) == "12.345")
        #expect(AmountFieldText.text(62.4, code: "GBP", locale: Self.en) == "62.40")
    }

    /// ⭐ 这条钉的是一次**真的会改数**的失败：编辑一笔 3 位小数币种的账时，
    /// 恒两位的预填会在**打开编辑页那一刻**就把第三位小数抹掉，
    /// 用户什么都没改、按一下保存，那一分钱就没了。
    @Test("⚠️⚠️ 3 位小数币种：预填→解析 往返不丢精度")
    func threeDecimalCurrencySurvivesPrefillRoundTrip() {
        let stored = 12.345
        let shown = AmountFieldText.text(stored, code: "KWD", locale: Self.en)
        #expect(AmountFieldText.parse(shown, locale: Self.en) == stored)
        // 对照：恒两位的老写法在同一个输入上会变成 12.35。
        #expect(String(format: "%.2f", stored) == "12.35")
    }

    @Test("⛔ 绝不带千分位：分组符号会跟小数点打架（德区的千分位就是「.」）")
    func textNeverGroups() {
        #expect(AmountFieldText.text(1234567.89, code: "GBP", locale: Self.en) == "1234567.89")
        #expect(AmountFieldText.text(1234567.89, code: "EUR", locale: Self.de) == "1234567,89")
        #expect(!AmountFieldText.text(1234567.89, code: "EUR", locale: Self.de).contains("."))
    }

    @Test("占位符 = 这个币种的零（德国人看 0,00；日元看 0）")
    func zeroPlaceholderIsLocalisedAndCurrencyAware() {
        #expect(AmountFieldText.zeroPlaceholder(code: "GBP", locale: Self.en) == "0.00")
        #expect(AmountFieldText.zeroPlaceholder(code: "EUR", locale: Self.de) == "0,00")
        #expect(AmountFieldText.zeroPlaceholder(code: "JPY", locale: Self.en) == "0")
        #expect(AmountFieldText.zeroPlaceholder(code: "KWD", locale: Self.en) == "0.000")
    }

    @Test("非有限值给空串（NaN 不该在输入框里长成一个词）")
    func nonFiniteGivesEmpty() {
        #expect(AmountFieldText.text(.nan, code: "GBP", locale: Self.en).isEmpty)
        #expect(AmountFieldText.text(.infinity, code: "GBP", locale: Self.en).isEmpty)
    }

    // MARK: ② 读 —— 接受面只许变宽

    /// ⛔ **这条是回归闸**：这几个输入在改动前（`Double(raw.replacing(",", "."))`）
    /// 全都能解析，改动后必须**解析成同一个数**。
    @Test("⚠️ 旧写法能读出来的，一个不落、值一模一样")
    func parseIsASupersetOfTheOldBehaviour() {
        let cases: [(String, Double)] = [
            ("12.50", 12.50), ("12,50", 12.50), ("0.01", 0.01), ("1234", 1234),
            (" 12.50 ", 12.50), ("12.345", 12.345), ("1,234", 1.234), ("1.234", 1.234),
        ]
        for (raw, expected) in cases {
            for locale in [Self.en, Self.de, Self.ar] {
                #expect(AmountFieldText.parse(raw, locale: locale) == expected,
                        "raw=\(raw) locale=\(locale.identifier)")
            }
        }
    }

    /// ⛔ **千分位一个都不许剥。** en_US 的「1,234」今天读出来是 **1.234**；
    /// 剥了分组符就变成 1234 —— 一个差一千倍的静默改数。
    /// 宁可让带千分位的输入解析失败（按钮是灰的，看得见），也不许它悄悄变成别的数。
    @Test("⚠️⚠️ 千分位不剥：「1,234」恒读作 1.234，永远不是 1234")
    func parseNeverStripsGroupingSeparators() {
        for locale in [Self.en, Self.de, Self.ar] {
            #expect(AmountFieldText.parse("1,234", locale: locale) == 1.234)
            #expect(AmountFieldText.parse("1,234", locale: locale) != 1234)
        }
        // 两个分隔符同时出现 = 读不出来（宁可拒绝，不猜）。
        #expect(AmountFieldText.parse("1.234,50", locale: Self.de) == nil)
    }

    @Test("额外认设备自己的小数分隔符（阿语区的 ٫），且只在它不是 . 也不是 , 时")
    func parseAlsoAcceptsExoticDeviceSeparator() {
        #expect(AmountFieldText.parse("12٫50", locale: Self.ar) == 12.50)
        // 英区设备上那个符号不是小数点，读不出来 —— 不多猜。
        #expect(AmountFieldText.parse("12٫50", locale: Self.en) == nil)
    }

    /// ⚠️⚠️ **这条钉的是一个「打得开却按不了保存」的表单。**
    /// `62.4.formatted(.number…locale(ar_EG))` 的原生输出是「٦٢٫٤٠」，
    /// 而 `Double("٦٢٫٤٠")` 是 nil —— 预填出来的串自己解析不回去。
    /// `AmountFieldText.text` 因此强制拉丁数码；⛔ 别把那一句去掉。
    @Test("⚠️⚠️ 非拉丁数码地区（ar / fa / my）：预填串必须是能读回来的 ASCII 数字")
    func textAlwaysUsesLatinDigits() {
        for id in ["ar_EG", "ar_SA", "fa_IR", "my_MM"] {
            let locale = Locale(identifier: id)
            let shown = AmountFieldText.text(62.40, code: "GBP", locale: locale)
            #expect(shown == "62.40", "\(id) → 「\(shown)」")
            #expect(AmountFieldText.parse(shown, locale: locale) == 62.40)
        }
        // ⚠️ 只换数码、不换小数点：欧陆那几档的「,」一个字符都不许动。
        #expect(AmountFieldText.text(62.40, code: "EUR", locale: Self.de) == "62,40")
        #expect(AmountFieldText.text(62.40, code: "EUR",
                                     locale: Locale(identifier: "fr_FR")) == "62,40")
    }

    @Test("空串 / 纯符号 / 字母 → nil（调用方一律当「还不能保存」）")
    func parseRejectsGarbage() {
        for raw in ["", "   ", ".", ",", "abc", "12abc", "--3"] {
            #expect(AmountFieldText.parse(raw, locale: Self.en) == nil, "raw=\(raw)")
        }
    }

    // MARK: ③ 往返 —— 预填出来的串必须存得回去

    @Test("⚠️⚠️ parse(text(v)) == v，四种地区 × 三种币种 × 一批金额")
    func roundTripsAcrossLocalesAndCurrencies() {
        let locales = ["en_GB", "de_DE", "fr_FR", "pt_PT", "ar_EG"].map { Locale(identifier: $0) }
        let cases: [(String, [Double])] = [
            ("GBP", [0, 0.01, 1, 12.5, 62.40, 999.99, 123456.78]),
            ("JPY", [0, 1, 1234, 987654]),
            ("KWD", [0, 0.001, 12.345, 9999.999]),
        ]
        for locale in locales {
            for (code, values) in cases {
                for v in values {
                    let shown = AmountFieldText.text(v, code: code, locale: locale)
                    #expect(AmountFieldText.parse(shown, locale: locale) == v,
                            "\(code) \(v) @\(locale.identifier) → 「\(shown)」")
                }
            }
        }
    }

    /// 输入框那一档与屏幕上那一档**说的是同一个数**：把预填读回来、再交给全 App
    /// 唯一那个金额渲染出口，得到的必须就是别处印着的那串字（宪章⑨）。
    @Test("⚠️ 预填读回来 → `SignedAmountText.string` == 胶囊/账单行印的那串字")
    func prefillAgreesWithTheAppWideMoneyString() {
        for v in [62.40, 148.00, 0.01, 1234.56] {
            let shown = AmountFieldText.text(v, code: "GBP", locale: Self.en)
            let parsed = AmountFieldText.parse(shown, locale: Self.en)
            #expect(parsed == v)
            #expect(SignedAmountText.string(parsed ?? .nan, code: "GBP")
                    == SignedAmountText.string(v, code: "GBP"))
        }
    }
}
