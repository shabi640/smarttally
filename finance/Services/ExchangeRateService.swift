// 文件名: ExchangeRateService.swift
//
// 汇率的**唯一**来源：网络 + 按天缓存 + 诚实三态。
//
// ⭐ 全 App 的网络请求只有两处（v7 AI 接口批起；2026-11-11 FX-A 订正，原来这里写的是「唯一一处」）：
//   ① 这个文件（`LiveExchangeRateFetcher`）：取汇率；
//   ② `finance/V7/Assistant/Cloud/RelayTransport.swift`：掌柜联网（经开发者自己的转发服务），**只在用户答了联网同意之后**才发，
//      每一发之前现读同意（`RelayTransport.allowed`），撤回之后一个字节都不发。
// 隐私标签与关于页那两句按这两处写；想在别处发请求之前，先想清楚这两句话还成不成立。
// 核实方式：`grep -rn "URLSession" finance/` 只在这两个文件里有调用（`CurrencyConversion.swift` 里那一处是注释）。
//
// 换算数学在 `CurrencyConversion.swift`（纯 Foundation，可命令行压测）。

import Foundation

// MARK: - 三态

/// 汇率的三种诚实状态（§0.8 ⑦）。
///
/// 以前是 `exchangeRate = 9.0` 这个硬编码初始值 —— 网络一失败，
/// 所有换算就静默用一个编出来的数。现在：拿不到就承认拿不到，
/// 旧缓存就标上日期，**绝不假装有今天的汇率**。
///
/// ⚠️ 名字沿用（PROJECT.md §3 引着它），payload 从**一个 Double** 换成了**一整张表** ——
/// 那个 Double 是写死的 GBP→CNY，全世界其余 164 个币种在它下面一律「无法换算」。
enum RateStatus: Equatable {

    /// 今天联通过（或今天已经缓存过）—— 这就是实时汇率。
    case fresh(ExchangeRateTable)

    /// 今天没能联通，用的是旧表。脚注要标 `rateDay` **并说明未能更新**。
    case stale(ExchangeRateTable)

    /// 一点汇率都没有 —— 显示端回退原币，绝不拿假汇率换算。
    ///
    /// ⚠️ 单币种月份也落在这一档（我们**刻意一次网都没打**），
    /// 而那种月份本来就没有换算这回事，所以「不可用」在界面上一个字都不该说。
    /// 判据见 `OverviewConversion.needsRates`。
    case unavailable

    /// 可用来换算的表；nil = 别换算，显示原币。
    var table: ExchangeRateTable? {
        switch self {
        case .fresh(let t):   return t
        case .stale(let t):   return t
        case .unavailable:    return nil
        }
    }

    /// 用的是旧表吗（脚注要不要加「未能更新」）。
    var isStale: Bool {
        if case .stale = self { return true }
        return false
    }
}

// MARK: - 抓取

/// 汇率抓取。抽成协议**只为了一件事**：让换算与缓存逻辑能在**零网络**下被单测。
protocol ExchangeRateFetching {
    /// 抓 `base` 的整张表。失败抛错（非 200 / 解码失败 / 超时都算）。
    func fetch(base: String) async throws -> ExchangeRateTable
}

/// 真·网络实现。⭐ 全 App 唯一的 `URLSession` 调用点。
struct LiveExchangeRateFetcher: ExchangeRateFetching {

    /// 供应方沿用既有的这一家（本机实测它本来就支持任意 base）：
    /// `latest/EUR`、`latest/CHF`、`latest/GBP` 全部 HTTP 200，`latest/GBP` 返回 **166 个币种**。
    private static let endpoint = "https://api.exchangerate-api.com/v4/latest/"

    /// 响应体。顶层还有 `provider` / `terms` / `time_last_updated` 等字段，只解码用得上的三个。
    private struct Response: Decodable {
        let base: String?
        /// **供应方自报的报价日**（"2026-08-11"）。比「我们抓取的那天」更准，脚注用它。
        let date: String?
        let rates: [String: Double]
    }

    let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    /// 下拉刷新不应耗尽 URLSession 默认的 60 秒等待；12 秒失败走现有 stale/unavailable。
    static let requestTimeout: TimeInterval = 12

    static func request(base: String) throws -> URLRequest {
        let code = base.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        // 非 ISO 码不发请求，避免路径注入或把整句话送到供应方。
        guard DraftAudit.isKnownCurrencyCode(code),
              let url = URL(string: endpoint + code) else { throw URLError(.badURL) }
        return URLRequest(url: url, timeoutInterval: requestTimeout)
    }

    func fetch(base: String) async throws -> ExchangeRateTable {
        let request = try Self.request(base: base)
        let code = request.url!.lastPathComponent
        let (data, response) = try await session.data(for: request)

        // ⚠️ **必须显式查状态码**。旧实现靠「解码失败」兜底 —— 那能兜住 404 的错误体
        // （实测它确实解不出 `{base,date,rates}`），但那是运气：供应方哪天把错误体
        // 改成带一个空 `rates` 的形状，我们就会把一张空表当成成功结果缓存一整天。
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }

        let decoded = try JSONDecoder().decode(Response.self, from: data)
        let table = ExchangeRateTable.sanitized(base: decoded.base ?? code,
                                                day: ExchangeRateService.dayString(Date()),
                                                quoteDate: decoded.date,
                                                rawRates: decoded.rates)
        // 一张只剩 base 自己的表换算不了任何东西 —— 当失败处理，别缓存它。
        guard table.rates.count >= 2 else { throw URLError(.cannotDecodeContentData) }
        return table
    }
}

// MARK: - 服务

/// 汇率服务：判定要不要打网、读写缓存、给出三态。
///
/// ⚠️ **是实例不是全局单例**：swift-testing 并行跑测试，一个全局可变的
/// `static var fetcher` 会让两条测试互相踩（A 装了假 fetcher，B 正好在这一刻读到它）。
/// 依赖全部从 init 进来，测试注入独立的 `UserDefaults(suiteName:)` 与固定的「今天」。
struct ExchangeRateService {

    /// 缓存 key（存整张表）。
    ///
    /// 旧实现有两代垃圾：本地化日期当 key（`Rate_08/08/2026`，每天新增一条永不清理，
    /// 而且换个地区就对不上）、以及单 key 的 `cachedRate = {rate, day}`。
    /// 前者顺手清、后者**迁移不删**（见 `migrateLegacyCacheIfNeeded`）。
    static let cacheKey = "cachedRateTable"

    /// 上一代的单汇率缓存 key。迁移读它，迁完删掉。
    static let legacyCacheKey = "cachedRate"

    let fetcher: any ExchangeRateFetching
    let defaults: UserDefaults
    /// 「现在」的注入点 —— 测试要能把时间钉死，否则跨零点跑的那次会随机翻车。
    let today: () -> Date

    init(fetcher: any ExchangeRateFetching = LiveExchangeRateFetcher(),
         defaults: UserDefaults = .standard,
         today: @escaping () -> Date = { Date() }) {
        self.fetcher = fetcher
        self.defaults = defaults
        self.today = today
    }

    /// 拿这个月该用的汇率状态。
    ///
    /// 判定顺序（每一步都对应一条裁定，**别换顺序**）：
    /// 1. `currencies.count <= 1` → 直接 `.unavailable`，**一次网络都不打**。
    ///    这是「单币种月份零网络请求」那条硬约束的**唯一**实现点，有单测钉着
    ///    （假 fetcher 数调用次数，期望 0）。
    /// 2. 缓存表的 `day == 今天` **且** `base == target` → `.fresh(cached)`，不打网。
    ///    沿用旧实现「今天已经取到过就不再打网」的语义，加了 base 判据 ——
    ///    用户在设置里换了主币种，昨天那张以旧主币种为 base 的表**依然能用**
    ///    （166 币种交叉换算），但今天该按新 base 重抓一次，让表的中心回到用户真正在用的币种。
    /// 3. 打网成功 → 写缓存 → `.fresh(new)`。
    /// 4. 失败（非 200 / 解码失败 / 超时）→ 有旧表就 `.stale(old)`，
    ///    **不写缓存**（别把失败当成功，否则今天就再也不会重试了）；没有就 `.unavailable`。
    ///
    /// - Parameter currencies: 这个月出现过的币种（`OverviewConversion.needsRates` 的同一批数据）。
    /// - Parameter target: 主币种，同时是抓取用的 base。
    func status(currencies: Set<String>, target: String) async -> RateStatus {
        // ① 单币种（或没有账）→ 没有换算这回事，零请求。
        let distinct = Set(currencies
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() }
            .filter { !$0.isEmpty })
        guard distinct.count >= 2 else { return .unavailable }

        let base = DraftAudit.isKnownCurrencyCode(target)
            ? target.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            : HomeCurrency.systemDefault

        purgeLegacyDatedKeys()
        Self.migrateLegacyCacheIfNeeded(defaults)

        let day = Self.dayString(today())
        let cached = readCache()

        // ② 今天已经按这个 base 取到过 → 就是实时的，不打网。
        if let cached, cached.day == day, cached.base == base {
            return .fresh(cached)
        }

        // ③ 打网。
        do {
            let fresh = try await fetcher.fetch(base: base)
            writeCache(fresh)
            return .fresh(fresh)
        } catch {
            // ④ 失败：有旧表就如实标日期用旧的，一点都没有就承认不可用。
            return cached.map { .stale($0) } ?? .unavailable
        }
    }

    // MARK: 缓存

    /// 存储用的扁平形状。**解码一律回流 `sanitized`** ——
    /// 缓存是可以被别的进程/旧版本写脏的，读进来的每一条都要重新过一遍筛子。
    private struct Stored: Codable {
        let base: String
        let day: String
        let quoteDate: String?
        let rates: [String: Double]
    }

    func readCache() -> ExchangeRateTable? {
        guard let data = defaults.data(forKey: Self.cacheKey),
              let stored = try? JSONDecoder().decode(Stored.self, from: data) else { return nil }
        let table = ExchangeRateTable.sanitized(base: stored.base,
                                                day: stored.day,
                                                quoteDate: stored.quoteDate,
                                                rawRates: stored.rates)
        // 只剩 base 自己的表换算不了任何东西，当没有。
        return table.rates.count >= 2 ? table : nil
    }

    private func writeCache(_ table: ExchangeRateTable) {
        let stored = Stored(base: table.base, day: table.day,
                            quoteDate: table.quoteDate, rates: table.rates)
        guard let data = try? JSONEncoder().encode(stored) else { return }
        defaults.set(data, forKey: Self.cacheKey)
    }

    /// 上上代的 `Rate_08/08/2026` 垃圾 key，顺手清（沿用旧实现的这段行为）。
    private func purgeLegacyDatedKeys() {
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix("Rate_") {
            defaults.removeObject(forKey: key)
        }
    }

    /// **存量迁移**（一次性）：上一代的 `cachedRate = {rate: Double, day: String}`
    /// 是一个写死的 GBP→CNY 汇率。把它包成一张两条目的表搬进新 key，然后删掉旧 key。
    ///
    /// 为什么值得写这段：不迁移的话，**升级当天正好断网的老用户会从「有旧汇率」
    /// 掉到「完全没有」** —— 一次纯粹由我们的重构造成的功能倒退。
    /// 姿势照 `migrateLedgerFlowEverRanIfNeeded` 那种「只补真、幂等、跑几次都一样」写。
    ///
    /// ⚠️ `quoteDate` 刻意留 `nil` 而不是填 `day`：旧缓存里那个日期是**我们抓取的那天**，
    /// 不是供应方的报价日。`rateDay` 会回落到 `day`，屏幕上显示的字与填 `day` 逐字相同，
    /// 但我们没有在存储里记下一句自己并不知道的事。
    static func migrateLegacyCacheIfNeeded(_ defaults: UserDefaults) {
        guard defaults.object(forKey: legacyCacheKey) != nil else { return }
        defer { defaults.removeObject(forKey: legacyCacheKey) }

        // 新 key 已经有表了 → 旧的没有价值，直接丢。
        guard defaults.data(forKey: cacheKey) == nil else { return }
        guard let dict = defaults.dictionary(forKey: legacyCacheKey),
              let rate = dict["rate"] as? Double,
              let day = dict["day"] as? String,
              rate.isFinite, rate > 0 else { return }

        let table = ExchangeRateTable.sanitized(base: "GBP", day: day, quoteDate: nil,
                                                rawRates: ["GBP": 1.0, "CNY": rate])
        let stored = Stored(base: table.base, day: table.day,
                            quoteDate: table.quoteDate, rates: table.rates)
        if let data = try? JSONEncoder().encode(stored) {
            defaults.set(data, forKey: cacheKey)
        }
    }

    // MARK: 日期

    /// "yyyy-MM-dd"。固定 POSIX —— 这是存储 key 的一部分，不能跟着地区变。
    static func dayString(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    /// 把 "2026-07-19" 变成给人看的「7月19日」/「19 Jul」/「19 juil.」。
    ///
    /// ⚠️ 判据是「**是不是中文**」，不是「是不是英文」：写成 `lang == "en"` 时
    /// 法/德/西/葡会掉进中文分支，一个法国用户会在汇率行上看到「7月19日」。
    /// 非中文一律 `"d MMM"` + `appLocale(lang)`，月名跟着语言走
    /// （fr →「19 juil.」、de →「19 Juli」、es →「19 jul」、pt →「19 jul.」）。
    ///
    /// ⛔ **日历必须显式钉公历**，别让它跟着 locale 走。`appLocale("en")` 是
    /// `en_<设备地区>`，而 `en_SA` 的默认日历是伊斯兰历、`en_IR` / `en_AF` 是波斯历 ——
    /// 不钉的话同一个汇率日 "2026-07-19" 在这三个地区会渲染成「5 Safr.」/「28 Tir」
    /// （本机实测；其余 60 个 en_ 地区逐字都是「19 Jul」）。`day` 是**公历**日期串
    /// （`dayString` 用 en_US_POSIX 生成、还是缓存 key 的一部分），
    /// 把它按别的历法重新纪年就是在说另一天。
    ///
    /// `locale` 只为单测存在（同 `ReviewView.monthLabel` 的 `now:`）：设备地区在
    /// 进程里改不了，而上面那条纪律恰恰只在 en_SA / en_IR / en_AF 上才看得见。
    static func dayLabel(_ day: String, lang: String, locale: Locale? = nil) -> String {
        let gregorian = Calendar(identifier: .gregorian)
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.calendar = gregorian
        parser.dateFormat = "yyyy-MM-dd"
        guard let date = parser.date(from: day) else { return day }
        let out = DateFormatter()
        let isChinese = lang.hasPrefix("zh")
        out.locale = locale ?? (isChinese ? Locale(identifier: "zh_CN") : appLocale(lang))
        out.calendar = gregorian
        // ⭐⭐ **一个日期不许被折行拆开**（2026-09-04 验收轮 2 · M-07）。
        // 这个串永远长在一句更长的口径句里（「≈ 按9月4日汇率折算」/
        // 「≈ converted at 4 Sep rates」），AX 大字号档那句要折行 ——
        // 实测（`51`，AX5 中文）折在「9月」与「4日」之间，读成两个日期。
        // · 非中文：`d MMM` 里那个空格换成 **U+00A0**（不折行空格，宽度与普通空格相同）；
        // · 中文：数字与汉字之间没有空格，靠 **U+2060 WORD JOINER**（零宽、两侧禁折）
        //   把「月」与后面的日数粘住 —— 同 `StatBlock.signGluedToAmount` 那条（LB11
        //   `WJ × ALL` 且 `ALL × WJ`：它只可能删掉折行机会，永远不会新增）。
        // ⚠️ 两个字符在 `DateFormatter` 的 pattern 里都不是模式字母 ⇒ 原样输出，
        //   ⛔ 不需要引号转义（本机实测：`M月\u{2060}d日` 出 `9月⁠4日`、`d\u{00A0}MMM` 出 `4 Sep`）。
        out.dateFormat = isChinese ? "M月\u{2060}d日" : "d\u{00A0}MMM"
        return out.string(from: date)
    }
}
