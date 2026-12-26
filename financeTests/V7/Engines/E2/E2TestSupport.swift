//
//  E2TestSupport.swift
//  financeTests · v7 引擎 E2（电力 · 街 · 店）
//
//  三个套件（PowerEngineTests / StreetEngineTests / ShopsEngineTests）共用的小工具：
//  · 门：三个套件挂公用的 `.v7Serial`（`financeTests/V7/Support/V7SerialTrait.swift`；原来的 `.e2Serial` / `E2Gate`
//    就是它的前身，T 于 2026-11-09 统一后删掉）。
//  · `E2World`：一份全新的内存库 + 钉死的时钟 / 设置（稿图那一刻：2026-11-24 09:41、结账日 1 号、GBP），用完复原。
//  · `E2UndoReplay`：撤销一条回执 = 调 E5 的真执行器 `HistoryEngine.undo`（原来是按契约语义自己逆序回放的替身，
//    E5 合流后改调真的 —— 证明的仍是「载荷够把库退回去」）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

// MARK: - 世界

@MainActor
final class E2World {
    let container: ModelContainer
    let ctx: ModelContext

    private let savedNow: () -> Date
    private let savedBillingDay: Int
    private let savedHome: String
    private let savedFirstOpen: Date?
    private let savedRenewCheck: Date?

    /// - Parameters:
    ///   - fixture: true = 种稿图数据集（`MockupFixture.seed`）；false = 空库。
    ///   - lang: 夹具的商家名 / 备注用哪种语言写。
    init(fixture: Bool = true, lang: String = "zh-Hans", now: Date? = nil, billingDay: Int = 1) throws {
        container = try SharedModelContainer.makeInMemoryContainer()
        ctx = ModelContext(container)
        savedNow = StreetClock.now
        savedBillingDay = StreetSettings.billingDay
        savedHome = StreetSettings.homeCurrency
        savedFirstOpen = StreetSettings.firstOpenAt
        savedRenewCheck = PowerEngine.lastRenewCheckAt
        let pinned = now ?? MockupFixture.now
        StreetClock.now = { pinned }
        StreetSettings.billingDay = billingDay
        StreetSettings.homeCurrency = "GBP"
        StreetSettings.firstOpenAt = MockupFixture.firstOpenAt
        PowerEngine.lastRenewCheckAt = nil
        StreetEvents.reset()
        if fixture { try MockupFixture.seed(into: ctx, lang: lang) }
    }

    func tearDown() {
        StreetClock.now = savedNow
        StreetSettings.billingDay = savedBillingDay
        StreetSettings.homeCurrency = savedHome
        StreetSettings.firstOpenAt = savedFirstOpen
        PowerEngine.lastRenewCheckAt = savedRenewCheck
        StreetEvents.reset()
    }

    // MARK: 读

    var transactions: [Transaction] { (try? ctx.fetch(FetchDescriptor<Transaction>())) ?? [] }
    var rules: [CategoryRule] { (try? ctx.fetch(FetchDescriptor<CategoryRule>())) ?? [] }
    var templates: [RecurringTemplate] { (try? ctx.fetch(FetchDescriptor<RecurringTemplate>())) ?? [] }
    var statements: [MonthStatement] { (try? ctx.fetch(FetchDescriptor<MonthStatement>())) ?? [] }
    var warranties: [WarrantyItem] { (try? ctx.fetch(FetchDescriptor<WarrantyItem>())) ?? [] }
    var plans: [PowerPlan] { (try? ctx.fetch(FetchDescriptor<PowerPlan>())) ?? [] }
    var records: [ChangeRecord] { HistoryEngine.recent(limit: 0, context: ctx) }

    /// 按库里的名字找店（默认店是英文规范名）。
    func shop(_ name: String) throws -> TransactionCategory {
        try #require(ShopsEngine.allShops(context: ctx).first { $0.name == name })
    }

    func tile(_ name: String, currency: String = "GBP") throws -> StreetEngine.ShopTile {
        try #require(StreetEngine.shops(currency: currency, context: ctx).first { $0.category.name == name })
    }

    // MARK: 写

    /// 直接插一行小票（不走 TransactionManager：测试要的是精确的行，不要幂等守卫 / 学规则）。
    @discardableResult
    func receipt(_ amount: Double, shop: String, at date: Date, currency: String = "GBP",
                 merchant: String = "Test", kind: LedgerEntryKind? = nil, source: String? = nil,
                 settledAt: Date? = nil) throws -> Transaction {
        let t = Transaction(amount: amount, currencyCode: currency, merchant: merchant, date: date,
                            category: shop, createdAt: date, entryKind: kind?.rawValue, settledAt: settledAt,
                            source: source)
        ctx.insert(t)
        try ctx.save()
        return t
    }
}

/// 收事件用的盒子（处理器是 escaping 的 @MainActor 闭包，捕获盒子比捕获 var 干净）。
@MainActor
final class E2EventLog {
    var names: [String] = []

    /// 登记一个处理器，把 E2 关心的事件按名字记下来。
    func listen() {
        StreetEvents.on { [weak self] event, _ in
            switch event {
            case .powerChanged: self?.names.append("power")
            case .shopsChanged: self?.names.append("shops")
            case .limitChanged(let name): self?.names.append("limit:\(name)")
            default: break
            }
        }
    }
}

/// 稿图那一天的某个时刻。
func e2Date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12, _ min: Int = 0) -> Date {
    MockupFixture.date(y, m, d, h, min)
}

/// 金额换成整数便士再比（Double 求和有尾差）。
func e2Cents(_ value: Double) -> Int { Int((value * 100).rounded()) }

// MARK: - 撤销回放

enum E2UndoReplay {

    /// 撤销一条回执：E5 的真执行器（逆序执行载荷、`undoneAt = now`、记一条「撤销了 …」、补发事件）。
    @MainActor
    static func undo(_ record: ChangeRecord, context: ModelContext) throws {
        try HistoryEngine.undo(record, context: context)
    }
}
