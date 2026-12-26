//
//  Localization.swift
//  finance
//
//  就地双语。全 App 的文案都走 L("中文", "English")，中文在前、写在调用点上。
//
//  v7（P0-A 精简）：只剩中 / 英两种语言，**语言跟系统走**——系统首选语言是中文
//  （zh-Hans / zh-Hant / zh-HK 都算）就是中文，其余一律英文。App 里没有语言开关，
//  也不再读 UserDefaults 里 1.0 存过的 `appLanguage`（老用户升级上来那个值还在
//  standard 域里，⛔ 别再用 `@AppStorage("appLanguage")` 去读它）。
//  调试 / 实拍可以用启动参数钉死：`-v7Lang zh` 或 `-v7Lang en`。
//
//  1.0 的 fr / de / es / pt 四语译文表（`Localization+Translations.swift`、
//  `LocalizationTable`、`translations/*.json`）已删除。
//

import Foundation

// MARK: - 语言

/// 当前 App 语言的单一取值来源。取值只有 `all` 里的两种。
enum AppLanguage {
    /// 支持的语言码。⚠️ 这些字符串是**逻辑判据**（`L()` 按前缀分派），不是给人看的标签。
    static let all: [String] = ["zh-Hans", "en"]

    /// 启动参数 `-v7Lang zh|en` 钉死的语言（进程内不变，所以用 `static let` 只解析一次）。
    /// 没给、或给了不认识的值 ⇒ nil，回到跟系统。
    static let launchOverride: String? = parseLaunchOverride(ProcessInfo.processInfo.arguments)

    /// 解析 `-v7Lang` 后面那个值：`zh` / `zh-Hans` → `"zh-Hans"`，`en` → `"en"`。
    static func parseLaunchOverride(_ arguments: [String]) -> String? {
        guard let i = arguments.firstIndex(of: "-v7Lang"), i + 1 < arguments.count else { return nil }
        switch arguments[i + 1].lowercased() {
        case "zh", "zh-hans": return "zh-Hans"
        case "en": return "en"
        default: return nil
        }
    }

    /// 系统首选语言映射到 App 支持的两种之一：zh → `"zh-Hans"`，其余一律 `"en"`。
    ///
    /// 口径：取 `Locale.preferredLanguages.first`，只看 language code
    /// （先让 `Locale` 正经解析，解析不出来才退回前两位比较 —— 防 "gsw-CH" 这类三字母码）。
    static var systemPreferred: String {
        let preferred = Locale.preferredLanguages.first ?? ""
        let code = (Locale(identifier: preferred).language.languageCode?.identifier
            ?? String(preferred.prefix(2))).lowercased()
        return code == "zh" ? "zh-Hans" : "en"
    }

    /// 当前语言代码：启动参数钉死的优先，否则跟系统。
    /// 测试宿主用的临时覆盖（渲染自检要在同一进程里切中英）；App 里永远是 nil。
    nonisolated(unsafe) static var testOverride: String? = nil

    static var current: String { testOverride ?? launchOverride ?? systemPreferred }

    /// 保留 1.0 的带 defaults 签名（掌柜那几处服务还在这样调用）。
    /// v7 起 defaults **不再参与**：结果与 `current` 完全相同。
    static func current(_ defaults: UserDefaults) -> String { current }
}

// MARK: - 文案

/// `L()` 第一个参数的类型 —— 看起来是字符串字面量，实际把**模板**和**实参**分开留住。
///
/// 1.0 用它拿中文模板去查四语译文表；表删了以后它只负责把插值渲染回中文，
/// 但签名保留，调用点一个字都不用改。
struct LStr: ExpressibleByStringInterpolation {
    /// 插值位写成 `%@` 的中文模板。
    let pattern: String
    /// 按出现顺序的实参（已经 `"\(…)"` 成字符串）。
    let args: [String]

    init(stringLiteral value: String) {
        pattern = value
        args = []
    }

    init(stringInterpolation s: StringInterpolation) {
        pattern = s.pattern
        args = s.args
    }

    /// 给 `L(zh:en:)` 用：中文侧本来就是运行时 String，没有插值可拆。
    init(pattern: String, args: [String] = []) {
        self.pattern = pattern
        self.args = args
    }

    struct StringInterpolation: StringInterpolationProtocol {
        var pattern = ""
        var args: [String] = []

        init(literalCapacity: Int, interpolationCount: Int) {
            pattern.reserveCapacity(literalCapacity + interpolationCount * 2)
            args.reserveCapacity(interpolationCount)
        }

        mutating func appendLiteral(_ literal: String) { pattern += literal }

        /// 泛型一网打尽：Int / Double / String / 任何 CustomStringConvertible。
        /// 结果与普通字符串插值逐字一致（都是 `"\(value)"`）。
        mutating func appendInterpolation<T>(_ value: T) {
            pattern += "%@"
            args.append("\(value)")
        }
    }

    /// 把模板里的 `%@` 按出现顺序换成实参。实参不够时多出来的 `%@` 原样留着。
    func rendered(_ template: String) -> String {
        guard !args.isEmpty else { return template }
        var out = ""
        out.reserveCapacity(template.utf8.count + 16)
        var rest = Substring(template)
        var next = 0
        while let hit = rest.range(of: "%@") {
            out += rest[..<hit.lowerBound]
            if next < args.count {
                out += args[next]
                next += 1
            } else {
                out += "%@"
            }
            rest = rest[hit.upperBound...]
        }
        out += rest
        return out
    }
}

/// 就地双语助手。**中文在前**——读源码就能看懂文案。
///
/// 用法：`L("中文", "English")`；第三参可显式传语言码（测试、或要钉死某种语言时）。
/// 分派口径：`lang` 以 `zh` 开头 → 中文；其余一律英文。
func L(_ zh: LStr, _ en: String, _ lang: String = AppLanguage.current) -> String {
    // 英文一律直引号（`ST.straightQuotes`）：正文字体 Noto Sans SC 把弯引号画成全角（“I’ ll”那种空隙），稿图英文版在 Chrome 里
    // 是窄的拉丁引号；D2 2026-11-09 在设计层 `ST.t` 先换了，总控把 `L()` 这支也换成同一口径（拼给模型的英文提示跟着变成直引号）。
    lang.hasPrefix("zh") ? zh.rendered(zh.pattern) : ST.straightQuotes(en)
}

/// 两侧都是**运行时 String**（不是字面量）时用这个 —— 比如
/// `L(zh: style.titleZH, en: style.titleEN)`。
///
/// ⛔ 别把它改成无标签的 `L(String, String, _)` 重载：String 字面量的默认类型是 String，
/// 一旦存在那个重载，`L("中文", "English")` 会被优先解析过去，绕开 `LStr` 的插值拆分。
func L(zh: String, en: String, _ lang: String = AppLanguage.current) -> String {
    L(LStr(pattern: zh), en, lang)
}

// MARK: - 日期 locale

/// 日期 / 数字格式化该用哪个 `Locale` —— 与 `L()` 并列的单一取值来源。
///
/// 裸 `Date.formatted()` 的默认 locale 是设备语言，与 App 语言无关；
/// 用法：链式 API 直接 `.locale(appLocale())`。
///
/// 规则：英文补设备地区（裸 `"en"` 是美式日期语序，英国用户要「9 Aug 2026」）；
/// 中文用裸语言码。
/// ⛔ 别顺手把它套到 `.currency(code:)` 上：金额的千分位与符号位置跟设备地区走。
func appLocale(_ lang: String = AppLanguage.current) -> Locale {
    guard lang.hasPrefix("en"), let r = Locale.current.region?.identifier else {
        return Locale(identifier: lang)
    }
    return Locale(identifier: "en_\(r)")
}
