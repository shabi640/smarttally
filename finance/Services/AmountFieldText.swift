// 文件名: AmountFieldText.swift
//
// **金额输入框里那串字**：怎么写进去（预填 / 占位）、怎么读回来（解析）。
//
// 为什么单独一个文件：这两件事是**同一条约定的两半**，而它们原来散在六个文件里 ——
// 写那半有三种写法、读那半有五份逐字重复的副本，谁也不知道另一半长什么样。
//
// ⭐ **它修的相**（2026-08-15 轮 19 VF4，A8 体验复走实拍）：
// ＋ 记一笔 → 点「常用」里的 Tesco 胶囊，胶囊底下那行印「上次 **£62,40**」，
// 而正上方那个大字金额框里预填的是「**£62.40**」—— **同一屏、同一笔钱、两种小数点**
// （宪章⑨「同一数据两处显示必须同口径」）。病因是两条路各自成表：
// · **显示**那一路（胶囊、账单行、段头）走 `.formatted(.currency(code:))` = **本地化**
//   （2026-09-03 起这一路改走 `MoneyFormatter`，同样本地化，多两条护栏；2026-10-18 U84 收完剩余出口）；
// · **预填**那一路走 `DraftAudit.formatAmount` = `String(format: "%.2f")` = **恒句点**。
//
// ⚠️ **`DraftAudit.formatAmount` 本身不许动**，它是另一条约定：确认卡片 / 快捷指令
// 候选值 / `isCurrentValue` 的字符串比较全都吃它的输出，那条通道要的正是「与地区无关的
// 稳定串」。这里换掉的只是**输入框**这一档的四个预填点与两个占位点。
//
// ⭐ 顺带修掉一条真的会**改数**的：预填原来恒写两位小数，于是编辑一笔 3 位小数币种
// （KWD/BHD，§7-31 刚认定它们可达）的账时，框里出现的是取到两位的值 ——
// 用户什么都没改、按一下保存，第三位小数就没了。现在位数取
// `MoneyRounding.minorUnits`，与全 App 的取整口径同一个来源。
//
// ⚠️ locale 取**设备地区**（`Locale.autoupdatingCurrent`，也就是 `.formatted()` 的默认值），
// 不是 App 语言：屏幕上那些金额（`SignedAmountText.money` → `MoneyFormatter`）
// 跟的就是设备地区，输入框要和它们对齐，而不是和界面语言对齐。
// 这也正是 decimalPad 键盘上印着的那颗点。

import Foundation

/// 金额输入框那一档的「写」与「读」。**两半必须住在一起** —— 分开住的那半年里，
/// 写那半本地化了、读那半没跟上，就是一个打得进去却存不下来的输入框。
enum AmountFieldText {

    /// 预填 / 占位用的数字串：**裸数字**（无币种符号）、**无千分位**、
    /// 小数位数按该币种的最小单位（JPY 0 位 / EUR 2 位 / KWD 3 位）。
    ///
    /// ⛔ **不许带千分位**：分组符号会和小数点打架 —— 德区的千分位就是「.」，
    /// 「1.234,50」喂给解析器只会得到一个坏值或一个差一千倍的数
    ///（同 `SettingsView.budgetPrefill` 的注释，那一处从一开始就是对的）。
    ///
    /// ⚠️⚠️ **数字一律拉丁数码**（`latinDigits(of:)`）：本机实测
    /// `62.4.formatted(.number…locale(ar_EG))` 渲出来的是「٦٢٫٤٠」，
    /// 而 `Double("٦٢٫٤٠")` 是 **nil** —— 直接给出一个**打得开却按不了保存**的表单
    ///（fa_IR「۶۲٫۴۰」、my_MM「၆၂.၄၀」同理）。这不是理论风险：`Locale.autoupdatingCurrent`
    /// 是**设备地区**，谁都可能把它设成埃及。改动前那半（`String(format: "%.2f")`）
    /// 恒出 ASCII 数码，所以这条是**新写法必须自己扛住**的回归点，钉在
    /// `AmountFieldTextTests.roundTripsAcrossLocalesAndCurrencies` 上。
    /// ⚠️ 只换**数码**、不换**小数点**：de/fr/pt/es 的「,」实测原样保留。
    ///
    /// - Parameter code: 币种码，只用来决定**小数位数**。
    static func text(_ value: Double, code: String,
                     locale: Locale = .autoupdatingCurrent) -> String {
        guard value.isFinite else { return "" }
        return value.formatted(.number
            .precision(.fractionLength(MoneyRounding.minorUnits(code)))
            .grouping(.never)
            .locale(latinDigits(of: locale)))
    }

    /// 同一个地区、但数码强制拉丁（`@numbers=latn`）。
    /// 本机实测：en/de/fr/pt/es/zh 的小数点**一个字符没变**（`.` 还是 `.`、`,` 还是 `,`），
    /// 变的只有 ar/fa/my 那几档的数码（连带它们的小数点回到 `.`）。
    private static func latinDigits(of locale: Locale) -> Locale {
        var components = Locale.Components(locale: locale)
        components.numberingSystem = Locale.NumberingSystem("latn")
        return Locale(components: components)
    }

    /// **次数 / 计量读数**那一档的预填串（R-T，课时卡）：裸数字、**无千分位**、
    /// 最多两位小数、拉丁数码。
    ///
    /// ⭐ 为什么不复用上面那个 `text(_:code:)`：那一半的小数位数**按币种最小单位**定，
    /// 而次数**没有币种**（一节课不是一英镑，碑在 `Transaction.quantity`）。
    /// ⚠️⚠️ **`.grouping(.never)` 一个字都不能省**：读那一半（`parse`）把「,」一律当
    /// 小数点，于是一个带千分位的预填串「1,000」会被读回 **1.0** —— 一次差一千倍的
    /// 静默改数，而它发生在「用户什么都没改、只按了一下保存」的路径上。
    /// ⚠️ 与**上屏**那一档（`StoredValueBalance.countText`，带千分位）刻意分成两个函数：
    /// 那一份是给人读的，这一份要能被 `parse` 原样读回来。
    static func countFieldText(_ value: Double, locale: Locale = .autoupdatingCurrent) -> String {
        guard value.isFinite else { return "" }
        return value.formatted(.number
            .precision(.fractionLength(0...2))
            .grouping(.never)
            .locale(latinDigits(of: locale)))
    }

    /// 这个币种的「零」——输入框的占位符，也就是「照着这个格式打」那句话本身。
    /// 写死的 `"0.00"` 对德国人是错的（他们写 `0,00`）、对日元是错的（`0`，没有小数位）。
    static func zeroPlaceholder(code: String,
                                locale: Locale = .autoupdatingCurrent) -> String {
        text(0, code: code, locale: locale)
    }

    /// 把输入框里的字读回一个数。读不出来给 nil（调用方一律当「还不能保存」处理）。
    ///
    /// ⭐ **接受面只许变宽、绝不许变窄**：这个函数取代的是全仓五份逐字重复的
    /// `Double(raw.replacingOccurrences(of: ",", with: "."))`。所以
    /// · 「.」照收、「,」照收（**一个字都没改**：以前能存下来的输入，现在一定还能存，
    ///   且解析出**同一个数**）；
    /// · 只**额外**认这台设备自己的小数分隔符（阿拉伯语区的 `٫` 那一族）——
    ///   在它既不是「.」也不是「,」时才多映射一次。
    /// ⛔ **千分位一个都不许剥**：en_US 的「1,234」今天解析成 1.234，剥了分组符就变成
    ///   1234 —— **一个差一千倍的静默改数**。宁可让一个带千分位的输入解析失败
    ///   （失败方向是「存不下去，按钮是灰的」，看得见），也不许它悄悄变成别的数。
    static func parse(_ raw: String, locale: Locale = .autoupdatingCurrent) -> Double? {
        var normalized = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        // 设备自己的那颗（阿语区 `٫`）——它就是 decimalPad 键盘上印着的那个字符。
        let separator = locale.decimalSeparator ?? "."
        if separator != "." && separator != "," {
            normalized = normalized.replacingOccurrences(of: separator, with: ".")
        }
        return Double(normalized)
    }
}

// MARK: - Foundation 正则的统一入口

/// NF29：正则始终交给 NSRegularExpression，避免系统版本改变 String 的执行引擎。
/// 放在既有纯 Foundation 源中，让 App、ailab、trace 的显式生产源集合共用同一实现。
enum ICURegex {
    enum NumberSemantics: Equatable {
        /// 旧 String 正则的数字包含汉字数字；迁移不得顺带缩成 ICU 的 decimal digit。
        case swiftNumber
        /// 原 NSString / NSRegularExpression 调用保留 ICU 的原生数字类。
        case icuDecimal
    }

    /// 只扩展输入中实际出现的数字标量，不改写输入，所以 UTF-16 索引和捕获内容不变。
    /// 汉字数字的 generalCategory 是字母，单用 ICU 的 \p{N} 仍会丢掉它们。
    static func compatiblePattern(_ pattern: String, in text: String,
                                  numbers: NumberSemantics) -> String {
        guard numbers == .swiftNumber, pattern.contains(#"\d"#) || pattern.contains(#"\D"#) else { return pattern }
        let extra = Set(text.unicodeScalars.filter { scalar in
            guard scalar.properties.numericType != nil else { return false }
            switch scalar.properties.generalCategory {
            case .decimalNumber, .letterNumber, .otherNumber: return false
            default: return true
            }
        }.map(\.value)).sorted().map { #"\x{"# + String($0, radix: 16) + "}" }.joined()
        let contents = #"\p{N}"# + extra
        let chars = Array(pattern)
        var result = ""
        var index = 0
        var inClass = false
        var quoted = false
        while index < chars.count {
            let ch = chars[index]
            if ch == "\\", index + 1 < chars.count {
                let next = chars[index + 1]
                if next == "Q" { quoted = true }
                if next == "E" { quoted = false }
                if !quoted, next == "d" {
                    result += inClass ? contents : "[" + contents + "]"
                } else if !quoted, next == "D" {
                    // ICU 支持嵌套字符集；在已有 [] 中仍保留补集的含义。
                    result += "[^" + contents + "]"
                } else {
                    result.append(ch)
                    result.append(next)
                }
                index += 2
                continue
            }
            if !quoted {
                if ch == "[" { inClass = true }
                if ch == "]" { inClass = false }
            }
            result.append(ch)
            index += 1
        }
        return result
    }

    private static func expression(_ pattern: String, text: String,
                                   options: String.CompareOptions,
                                   numbers: NumberSemantics) -> NSRegularExpression? {
        let regexOptions: NSRegularExpression.Options = options.contains(.caseInsensitive) ? [.caseInsensitive] : []
        return try? NSRegularExpression(pattern: compatiblePattern(pattern, in: text, numbers: numbers),
                                        options: regexOptions)
    }

    static func range(of pattern: String, in text: String, options: String.CompareOptions,
                      range: Range<String.Index>? = nil,
                      numbers: NumberSemantics = .swiftNumber) -> Range<String.Index>? {
        guard let regex = expression(pattern, text: text, options: options, numbers: numbers) else { return nil }
        let search = NSRange(range ?? (text.startIndex..<text.endIndex), in: text)
        let match: NSTextCheckingResult?
        if options.contains(.backwards) {
            let matches = regex.matches(in: text, range: search)
            match = options.contains(.anchored)
                ? matches.last(where: { NSMaxRange($0.range) == NSMaxRange(search) }) : matches.last
        } else {
            let matchingOptions: NSRegularExpression.MatchingOptions = options.contains(.anchored) ? [.anchored] : []
            match = regex.firstMatch(in: text, options: matchingOptions, range: search)
        }
        guard let match else { return nil }
        return Range(match.range, in: text)
    }

    static func replacingOccurrences(of pattern: String, in text: String, with replacement: String,
                                     options: String.CompareOptions, range: Range<String.Index>? = nil,
                                     numbers: NumberSemantics = .swiftNumber) -> String {
        guard let regex = expression(pattern, text: text, options: options, numbers: numbers) else { return text }
        let search = NSRange(range ?? (text.startIndex..<text.endIndex), in: text)
        let matchingOptions: NSRegularExpression.MatchingOptions = options.contains(.anchored) ? [.anchored] : []
        return regex.stringByReplacingMatches(in: text, options: matchingOptions, range: search,
                                              withTemplate: replacement)
    }
}

extension String {
    /// 非正则选项继续交给原 API；正则只在这里转入 ICU，不改变调用方的范围类型。
    func icuRange(of pattern: String, options: String.CompareOptions = [],
                  range: Range<String.Index>? = nil, locale: Locale? = nil,
                  numbers: ICURegex.NumberSemantics = .swiftNumber) -> Range<String.Index>? {
        guard options.contains(.regularExpression) else {
            return self.range(of: pattern, options: options, range: range, locale: locale)
        }
        return ICURegex.range(of: pattern, in: self, options: options, range: range, numbers: numbers)
    }

    func icuReplacingOccurrences(of pattern: String, with replacement: String,
                                 options: String.CompareOptions = [], range: Range<String.Index>? = nil,
                                 numbers: ICURegex.NumberSemantics = .swiftNumber) -> String {
        guard options.contains(.regularExpression) else {
            return replacingOccurrences(of: pattern, with: replacement, options: options, range: range)
        }
        return ICURegex.replacingOccurrences(of: pattern, in: self, with: replacement,
                                             options: options, range: range, numbers: numbers)
    }
}
