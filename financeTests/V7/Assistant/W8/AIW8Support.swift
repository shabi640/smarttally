//
//  AIW8Support.swift
//  financeTests · v7 AI 接口批第四轮 · 单元 W8（现成的数）共用的夹具
//
//  两种世界：
//  · `W8World`：空的内存库 + 九家默认店，小票全由测试自己种（`seedSpending()` 那一套的每个数都写在下面，测试里的期望值是手算的）；
//  · 稿图数据集（`B3World` / `B4World`）：钱庄页、外币街这些要对界面的，拿界面上同一个数对拍。
//  走注册表那个口子（带读取的门：新参数不在工具定义里就是 `invalid`），`show: true` 走 B3 的替身。
//  汇率：外币街读的是 `ExchangeRateService().readCache()`（`UserDefaults.standard` 里那张缓存表）；测试经界面那条路
//  （`status(currencies:target:)` + 假抓取）把表写进去，跑完原样放回（`W8Rates.keep`）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@MainActor
final class W8World {
    let container: ModelContainer
    let context: ModelContext
    let services: AssistantServices
    let presenter = B3FakePresenter()
    var now: Date

    private let savedBillingDay: Int
    private let savedHome: String
    private let savedFirstOpen: Date?

    /// - Parameters:
    ///   - billingDay: 结账日（1 = 自然月）。
    ///   - now: 「现在」，默认稿图那一刻 2026-11-24（周二）09:41。
    init(billingDay: Int = 1, now: Date = MockupFixture.now) throws {
        savedBillingDay = StreetSettings.billingDay
        savedHome = StreetSettings.homeCurrency
        savedFirstOpen = StreetSettings.firstOpenAt
        MockupFixture.apply(settings: ())
        StreetSettings.billingDay = billingDay
        StreetEvents.reset()
        container = try SharedModelContainer.makeInMemoryContainer()
        context = ModelContext(container)
        for shop in DefaultShops.all {
            context.insert(TransactionCategory(name: shop.canonicalName, systemKey: shop.systemKey, iconName: shop.iconName,
                                               sortOrder: shop.sortOrder, createdAt: MockupFixture.firstOpenAt))
        }
        try context.save()
        services = AssistantServices(handles: AssistantHandleStore(), help: AssistantHelpIndex(sections: []), eval: AssistantEvalState())
        self.now = now
    }

    func tearDown() {
        StreetSettings.billingDay = savedBillingDay
        StreetSettings.homeCurrency = savedHome
        StreetSettings.firstOpenAt = savedFirstOpen
        StreetEvents.reset()
    }

    /// 一张店里的小票（`shop` 是规范名：Coffee / Food / Travel / Shopping …）。商户用品类名，不用真公司名。
    @discardableResult
    func spend(_ amount: Double, _ shop: String, _ y: Int, _ m: Int, _ d: Int, hour: Int = 12, merchant: String = "W8 小店",
               note: String? = nil, currency: String = "GBP", taxTag: String? = nil, entryKind: String? = nil) -> Transaction {
        let date = MockupFixture.date(y, m, d, hour, 0)
        let t = Transaction(amount: amount, currencyCode: currency, merchant: merchant, date: date, category: shop,
                            createdAt: date, note: note, entryKind: entryKind, taxTag: taxTag)
        context.insert(t)
        return t
    }

    /// `seedSpending()` 种的那一套（结账日 1 号、「现在」11.24 09:41）。每一张都在这里，下面的数是照着它们手算的：
    ///
    /// | 日子 | 店 | 金额 | 商户 · 备注 |
    /// |---|---|---|---|
    /// | 2026-11-03 | 咖啡 | £4.50 | 街角咖啡 |
    /// | 2026-11-04 | 出行 | £2.80 | 城市地铁 · 地铁 |
    /// | 2026-11-05 | 吃饭 | £20.00 | 面馆 |
    /// | 2026-11-08 | 买买 | £30.00 | 杂货铺 |
    /// | 2026-11-10 | 咖啡 | £6.00 | 街角咖啡 |
    /// | 2026-11-11 | 咖啡 | −£1.50（退款） | 街角咖啡 |
    /// | 2026-11-12 | 出行 | £15.00 | 出租车行 · 打车去机场 |
    /// | 2026-11-15 | 咖啡 | ¥1,200 | 喫茶店 |
    /// | 2026-11-20 | 吃饭 | £12.50 | 外卖小哥 · 外卖 |
    /// | 2026-11-20 | 进账 | −£3,000（工资，不是花销） | 公司 |
    /// | 2026-11-21 | 出行 | £2.80 | 城市地铁 |
    /// | 2026-11-24 08:00 | 咖啡 | £3.20 | 街角咖啡（今天） |
    /// | 2026-11-26 | 吃饭 | £8.00 | 面馆（还没到的日子：截到今天的数里没有它） |
    /// | 2026-10-02 / 10-15 / 10-28 | 咖啡 / 吃饭 / 出行 | £5 / £30 / £10 | 上一期 |
    /// | 2026-09-09 / 09-30 | 咖啡 / 吃饭 | £11 / £9 | 上上期 |
    /// | 2025-11-02 / 11-09 / 11-12 / 11-18 | 咖啡 / 吃饭 / 买买 / 吃饭 | £3 / £6 / £50 / £25 | 去年同期 |
    /// | 2025-11-24 20:00 | 咖啡 | £4.00 | 去年同期的最后一天（算） |
    /// | 2025-11-26 | 出行 | £9.00 | 去年同期之外（同样 24 天截到 11-24） |
    /// | 2025-11-10 | 咖啡 | ¥900 | 去年的日元 |
    /// | 2025-10-10 | 咖啡 | £7.00 | 去年 10 月 |
    ///
    /// 手算：本期（11.01–11.24，24 天）GBP = 4.5 + 2.8 + 20 + 30 + 6 − 1.5 + 15 + 12.5 + 2.8 + 3.2 = **95.30**（10 张），JPY ¥1,200（1 张）；
    /// 日均 95.30 / 24 = 3.9708 → **3.97**，¥1,200 / 24 = **50**；
    /// 上一期 GBP 45.00（31 天，日均 1.4516 → 1.45）；上上期 20.00；
    /// 去年同期（2025-11-01–11-24）GBP = 3 + 6 + 50 + 25 + 4 = **88.00** ⇒ 差 **7.30**；去年 10 月 7.00；
    /// 咖啡 + 吃饭：咖啡 4.5 + 6 − 1.5 + 3.2 = 12.20（4 张）、吃饭 20 + 12.5 = 32.50（2 张）⇒ **44.70**（6 张）；
    /// 除了出行：95.30 − (2.8 + 15 + 2.8) = **74.70**（7 张）；再除了买买：44.70（6 张）；
    /// 「地铁」：2.8 + 2.8 = **5.60**（2 张）；「打车」：15.00；「外卖」：12.50。
    func seedSpending() throws {
        spend(4.50, "Coffee", 2026, 11, 3, merchant: "街角咖啡")
        spend(2.80, "Travel", 2026, 11, 4, merchant: "城市地铁", note: "地铁")
        spend(20.00, "Food", 2026, 11, 5, merchant: "面馆")
        spend(30.00, "Shopping", 2026, 11, 8, merchant: "杂货铺")
        spend(6.00, "Coffee", 2026, 11, 10, merchant: "街角咖啡")
        spend(-1.50, "Coffee", 2026, 11, 11, merchant: "街角咖啡")
        spend(15.00, "Travel", 2026, 11, 12, merchant: "出租车行", note: "打车去机场")
        spend(1_200, "Coffee", 2026, 11, 15, merchant: "喫茶店", currency: "JPY")
        spend(12.50, "Food", 2026, 11, 20, merchant: "外卖小哥", note: "外卖")
        spend(-3_000, "salary", 2026, 11, 20, merchant: "公司", entryKind: LedgerEntryKind.income.rawValue)
        spend(2.80, "Travel", 2026, 11, 21, merchant: "城市地铁")
        spend(3.20, "Coffee", 2026, 11, 24, hour: 8, merchant: "街角咖啡")
        spend(8.00, "Food", 2026, 11, 26, merchant: "面馆")
        spend(5.00, "Coffee", 2026, 10, 2)
        spend(30.00, "Food", 2026, 10, 15)
        spend(10.00, "Travel", 2026, 10, 28)
        spend(11.00, "Coffee", 2026, 9, 9)
        spend(9.00, "Food", 2026, 9, 30)
        spend(3.00, "Coffee", 2025, 11, 2)
        spend(6.00, "Food", 2025, 11, 9)
        spend(50.00, "Shopping", 2025, 11, 12)
        spend(25.00, "Food", 2025, 11, 18)
        spend(4.00, "Coffee", 2025, 11, 24, hour: 20)
        spend(9.00, "Travel", 2025, 11, 26)
        spend(900, "Coffee", 2025, 11, 10, currency: "JPY")
        spend(7.00, "Coffee", 2025, 10, 10)
        try context.save()
    }

    /// 读取 / 展示都过门（定义里没有的键 ⇒ invalid）；`get_spending` / `get_bank` 的 `show: true` 走替身（后注册的顶掉先注册的）。
    var registry: AssistantToolRegistry {
        AssistantToolRegistry(tools: AssistantReadToolsNumbers.tools + AssistantReadToolsMore.tools + AssistantShowTools.tools
                                   + AssistantReadToolsLedger.tools
                                   + AssistantReadGate.wrap([AssistantToolGetSpending(presenter: presenter), AssistantToolGetBank(presenter: presenter)]))
    }

    func ctx(now: Date? = nil, lang: String = "zh-Hans") -> AssistantToolContext {
        AssistantToolContext(modelContext: context, now: now ?? self.now, lang: lang, services: services)
    }

    func call(_ name: String, _ input: AssistantJSON, now: Date? = nil, lang: String = "zh-Hans") async -> AssistantToolResult {
        await registry.call(name: name, input: input, ctx: ctx(now: now, lang: lang))
    }
}

/// 稿图数据集那两种世界也走同一套带门的注册表（钱庄、外币街要对界面上的数）。
@MainActor
enum W8Registry {
    static func standardReads(presenter: B3FakePresenter) -> AssistantToolRegistry {
        AssistantToolRegistry(tools: AssistantReadToolsNumbers.tools + AssistantReadToolsMore.tools + AssistantShowTools.tools
                                   + AssistantReadToolsLedger.tools
                                   + AssistantReadGate.wrap([AssistantToolGetSpending(presenter: presenter), AssistantToolGetBank(presenter: presenter)]))
    }
}

// MARK: - 汇率缓存

/// 假抓取：把给的那张表当「今天抓到的」交回去（外币街那条路 `ExchangeRateService.status` 会把它写进缓存）。
struct W8FakeFetcher: ExchangeRateFetching {
    let table: ExchangeRateTable
    func fetch(base: String) async throws -> ExchangeRateTable { table }
}

@MainActor
enum W8Rates {
    static let cacheKeys = [ExchangeRateService.cacheKey, ExchangeRateService.legacyCacheKey]

    /// 跑 `body` 之前记下 `UserDefaults.standard` 里汇率缓存的原样，跑完放回（测试进程就是 App 进程，那张表是 App 的）。
    static func keep(_ body: () async throws -> Void) async rethrows {
        let defaults = UserDefaults.standard
        let saved = cacheKeys.map { defaults.object(forKey: $0) }
        defer {
            for (key, value) in zip(cacheKeys, saved) {
                if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
            }
        }
        try await body()
    }

    /// 清掉缓存（「手机上还没有汇率」）。
    static func clear() {
        for key in cacheKeys { UserDefaults.standard.removeObject(forKey: key) }
    }

    /// 经外币街那条路把一张表写进缓存：没有缓存 ⇒ `status` 去「抓」（假的）⇒ 写缓存。`day` = 那张表是哪天抓的。
    static func install(base: String = "GBP", day: String, quoteDate: String?, rates: [String: Double]) async {
        clear()
        let table = ExchangeRateTable.sanitized(base: base, day: day, quoteDate: quoteDate, rawRates: rates)
        let service = ExchangeRateService(fetcher: W8FakeFetcher(table: table), defaults: .standard, today: { MockupFixture.now })
        _ = await service.status(currencies: Set(rates.keys), target: base)
    }
}

extension AssistantToolResult {
    var w8Value: AssistantJSON? { if case .ok(let v) = self { return v }; return nil }
    var w8Code: String? { error?.code.rawValue }
}

extension AssistantJSON {
    var w8Number: Double { doubleValue ?? .nan }

    /// `[{cur, …}]` 里 `cur` 等于 `code` 的那一项。
    func w8Entry(_ code: String) -> AssistantJSON? {
        arrayValue?.first { $0["cur"]?.stringValue == code }
    }
}

/// 两个金额在最小单位上相等（容差半分）。
func w8Same(_ a: Double?, _ b: Double) -> Bool {
    guard let a else { return false }
    return abs(a - b) < 0.005
}
