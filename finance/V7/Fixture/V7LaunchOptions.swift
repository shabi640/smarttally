//
//  V7LaunchOptions.swift
//  finance · v7 夹具（P0-C1，契约 §3「启动参数」）
//
//  解析 `ProcessInfo.processInfo.arguments` 里的八个调试参数（成对出现：`-flag value`）：
//    -v7Fixture mockup        内存库 + MockupFixture.seed（SharedModelContainer 第一次建容器时）
//    -v7Screen <id>           开到某一屏的状态（P1-N / MockupScreenRegistry 用）
//    -v7Lang zh|en            钉死语言（P0-A / P1-N 接到 AppLanguage）
//    -v7Theme dark|light      钉死夜街 / 白天（P1-N 接到 preferredColorScheme）
//    -v7Now <ISO8601>         钉死 StreetClock.now
//    -v7Sub <档名>            订阅开在哪一档（第三轮 S0；只在 DEBUG 构建里认，见 SubscriptionLaunch；档名 = SubscriptionFixture）
//    -v7SubScript <k=v,…>     订阅动作的结果（购买 / 恢复 / 兑码 / 管理弹层；只对假实现有用，见 SubscriptionLaunchScript）
//    -v7Consent granted       夹具启动之后联网同意直接是「点过同意」（只在 DEBUG 构建里认，见 `financeApp.init`；界面测试用：订阅页 / 设置 › 订阅上点「开始订阅」「兑换」
//                             要先过同意的闸，测纸条的那几条不想每次先走一遍同意卡；POST-1.0 1.8）。没给 = 夹具照旧从「没问过」开始
//    -v7DebugCloseNoticeIn <秒>  页面地图 H7（通知）拍图用的调试口子（只在 DEBUG 构建 + 夹具模式下认，见本文件末尾；不进 `Parsed`）：
//                             App 起来、启动维护跑完之后自己排一条真的 22:00 收摊通知、这么多秒后响（要通知权限，见 `NotificationEngine.scheduleDebugCloseNotice`）
//  纯 Foundation，只读；全部是静态 `let`（进程内只解析一次）。
//

import Foundation

enum V7LaunchOptions {

    /// 解析结果（测试直接喂参数数组，不碰真进程参数）。
    struct Parsed: Equatable {
        var fixture: String?
        var screen: String?
        var lang: String?
        var theme: String?
        var nowArgument: String?
        var sub: String?
        var subScript: String?
        var consent: String?

        var isMockupFixture: Bool { fixture == "mockup" }
    }

    static let parsed: Parsed = parse(ProcessInfo.processInfo.arguments)

    static var fixture: String? { parsed.fixture }
    static var screen: String? { parsed.screen }
    /// 原样的 "zh" / "en"（大小写不敏感地归一成小写）。
    static var lang: String? { parsed.lang }
    static var theme: String? { parsed.theme }
    static var nowArgument: String? { parsed.nowArgument }
    /// `-v7Sub`：原样（档名怎么认见 `SubscriptionLaunch.mode`）。
    static var sub: String? { parsed.sub }
    /// `-v7SubScript`：原样。
    static var subScript: String? { parsed.subScript }
    /// `-v7Consent`：小写后的原样（现在只认 "granted"）。
    static var consent: String? { parsed.consent }

    /// `-v7Fixture mockup`。
    static var isMockupFixture: Bool { parsed.isMockupFixture }

    /// `-v7Lang` 换成 `AppLanguage` 的取值："zh" → "zh-Hans"，"en" → "en"；没给 / 不认识 → nil。
    static var appLanguage: String? { appLanguage(for: parsed.lang) }

    /// `-v7Theme`：dark → true，light → false；没给 / 不认识 → nil（跟系统）。
    static var prefersDark: Bool? {
        switch parsed.theme {
        case "dark": return true
        case "light": return false
        default: return nil
        }
    }

    /// 钉死的「现在」：`-v7Now` 优先；否则 `-v7Fixture mockup` 时是稿图那一刻；都没有 = nil（用系统时间）。
    static let pinnedNow: Date? = {
        if let text = parsed.nowArgument, let date = parseDate(text) { return date }
        if parsed.isMockupFixture { return mockupNow }
        return nil
    }()

    /// 稿图那一刻：2026-11-24（周二）09:41，本地时区（`StreetClock.calendar.timeZone`）。
    /// `MockupFixture.now` 就是它（放在这里是为了让 StreetClock 不依赖整个夹具文件）。
    static var mockupNow: Date {
        var comps = DateComponents()
        comps.year = 2026; comps.month = 11; comps.day = 24; comps.hour = 9; comps.minute = 41
        // 兜底（公历拼不出来时，实际不会发生）= 2026-11-24T09:41:00Z，伦敦冬令时那一刻。
        return StreetClock.calendar.date(from: comps) ?? Date(timeIntervalSince1970: 1_795_513_260)
    }

    // MARK: - 解析（纯函数）

    static func parse(_ args: [String]) -> Parsed {
        func value(after flag: String) -> String? {
            guard let i = args.lastIndex(of: flag), i + 1 < args.count else { return nil }
            let v = args[i + 1].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !v.isEmpty, !v.hasPrefix("-v7") else { return nil }
            return v
        }
        return Parsed(fixture: value(after: "-v7Fixture")?.lowercased(),
                      screen: value(after: "-v7Screen"),
                      lang: value(after: "-v7Lang")?.lowercased(),
                      theme: value(after: "-v7Theme")?.lowercased(),
                      nowArgument: value(after: "-v7Now"),
                      sub: value(after: "-v7Sub"),
                      subScript: value(after: "-v7SubScript"),
                      consent: value(after: "-v7Consent")?.lowercased())
    }

    static func appLanguage(for lang: String?) -> String? {
        switch lang {
        case "zh", "zh-hans", "zh_hans", "cn": return "zh-Hans"
        case "en": return "en"
        default: return nil
        }
    }

    /// `-v7Now` 接受：带时区的 ISO 8601（"2026-11-24T22:10:00Z" / "+00:00"，可带小数秒）；
    /// 不带时区的本地时刻（"2026-11-24T22:10:00" / "2026-11-24T22:10" / "2026-11-24 22:10"）；
    /// 只有日期（"2026-11-24" = 那天本地 00:00）。本地 = `StreetClock.calendar.timeZone`。
    static func parseDate(_ text: String, timeZone: TimeZone = StreetClock.calendar.timeZone) -> Date? {
        let raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let iso = ISO8601DateFormatter()
        for options: ISO8601DateFormatter.Options in [[.withInternetDateTime],
                                                      [.withInternetDateTime, .withFractionalSeconds]] {
            iso.formatOptions = options
            if let d = iso.date(from: raw) { return d }
        }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = timeZone
        for pattern in ["yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd HH:mm:ss",
                        "yyyy-MM-dd HH:mm", "yyyy-MM-dd"] {
            f.dateFormat = pattern
            if let d = f.date(from: raw) { return d }
        }
        return nil
    }
}

#if DEBUG
// MARK: - 调试口子（只在 DEBUG 构建里有，Release 编译期就没有）

extension V7LaunchOptions {

    static let debugCloseNoticeArgument = "-v7DebugCloseNoticeIn"

    /// `-v7DebugCloseNoticeIn <秒>`：页面地图 H7（通知）拍图用。有值 = 启动之后排一条 22:00 收摊通知、这么多秒后响（`financeApp.startUp` 读它）。
    /// 只在夹具模式（`-v7Fixture mockup`）下认；进程内只解析一次。
    static let debugCloseNoticeSeconds: TimeInterval? = parseDebugCloseNotice(arguments: ProcessInfo.processInfo.arguments)

    /// 纯函数（单测喂参数）：不是夹具模式 ⇒ nil；没给 / 值不是正数 / 不是有限的数 ⇒ nil；最小取 1 秒。
    static func parseDebugCloseNotice(arguments: [String]) -> TimeInterval? {
        guard parse(arguments).isMockupFixture,
              let i = arguments.lastIndex(of: debugCloseNoticeArgument), i + 1 < arguments.count,
              let seconds = Double(arguments[i + 1].trimmingCharacters(in: .whitespacesAndNewlines)),
              seconds.isFinite, seconds > 0 else { return nil }
        return max(1, seconds)
    }
}
#endif
