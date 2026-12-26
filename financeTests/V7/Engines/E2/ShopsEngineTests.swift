//
//  ShopsEngineTests.swift
//  financeTests · v7 引擎 E2 —— 店的管理（开 / 改名 / 合并 / 关 / 再开 / 排序 / 定额度）
//
//  数字来源：DATA-NOTES / DefaultShops（默认九家照 05 屏：咖啡 · 吃饭 · 日用 · 出行 · 买买 · 玩乐 · 房子 · 订阅 · 其他）、
//  30 屏「合并之后：吃饭铺变成 £461.80 · 22 次；咖啡铺的 £120 作废」（记了星巴克之后：吃饭 388 + 咖啡 73.80、12 + 10 次）、
//  FIXTURE.md §3（咖啡 3 条规则、宠物 9 月关的）、§5（房租 / 电费两条模板指向房子）、§7（保修柜的 shopName）。
//  撤销用 `E2UndoReplay`（按 E5 简报的语义逆序执行载荷）验证「载荷够退回去」。
//  跑法：`bash scripts/v7/test.sh financeTests/ShopsEngineTests`
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.serialized, .v7Serial)
@MainActor
struct ShopsEngineTests {

    // MARK: - 默认九家

    @Test func seedIfEmptyPlantsNineInScreen05Order() throws {
        let w = try E2World(fixture: false)
        defer { w.tearDown() }
        try ShopsEngine.seedIfEmpty(context: w.ctx)
        let names = ShopsEngine.openShops(context: w.ctx).map(\.name)
        #expect(names == ["Coffee", "Food", "Grocery", "Travel", "Shopping", "Fun", "Home", "Subs", "Other"])
        try ShopsEngine.seedIfEmpty(context: w.ctx)
        #expect(ShopsEngine.allShops(context: w.ctx).count == 9)
        let ids = Set(ShopsEngine.allShops(context: w.ctx).map(\.shopID))
        #expect(ids.count == 9)
    }

    @Test func defaultShopsShape() {
        let shops = ShopsEngine.defaultShops(lang: "zh-Hans")
        #expect(shops.count == 9)
        #expect(shops.first?.name == "Coffee")
        #expect(shops.first?.systemKey == "coffee")
        #expect(shops.first?.iconName == "cup")
        #expect(shops.first?.zh == "咖啡")
        #expect(shops.first?.en == "Coffee")
        #expect(shops.map(\.systemKey) == ["coffee", "eat", "daily", "go", "buy", "play", "home", "sub", "other"])
    }

    // MARK: - 开新店

    @Test func createOpensAUserShopAtTheEnd() throws {
        let w = try E2World(fixture: false)
        defer { w.tearDown() }
        try ShopsEngine.seedIfEmpty(context: w.ctx)
        let log = E2EventLog()
        log.listen()
        let (gym, record) = try ShopsEngine.create(name: " 健身 ", iconName: "gym", limit: 60, context: w.ctx)
        #expect(gym.name == "健身")
        #expect(gym.isUserCreated)
        #expect(gym.systemKey == nil)
        #expect(gym.iconName == "gym")
        #expect(gym.monthlyLimit == 60)
        #expect(record.changeKind == .addShop)
        #expect(record.undoable)
        #expect(record.entityIDs == [gym.shopID])
        #expect(ShopsEngine.openShops(context: w.ctx).last?.name == "健身")
        #expect(StreetEngine.shops(currency: "GBP", context: w.ctx).last?.category.name == "健身")
        #expect(log.names.contains("shops"))
        // 同一刻（时钟钉死）再开一家：身份不撞。
        let (yoga, _) = try ShopsEngine.create(name: "瑜伽", iconName: "people", limit: nil, context: w.ctx)
        #expect(yoga.shopID != gym.shopID)
        #expect(ShopsEngine.shop(id: gym.shopID, context: w.ctx) === gym)
        #expect(ShopsEngine.shop(id: yoga.shopID, context: w.ctx) === yoga)
        // 撤销 = 这家店没了。
        try E2UndoReplay.undo(record, context: w.ctx)
        #expect(!ShopsEngine.allShops(context: w.ctx).contains { $0.name == "健身" })
    }

    @Test func createRejectsDuplicatesAndReservedNames() throws {
        let w = try E2World(fixture: false)
        defer { w.tearDown() }
        try ShopsEngine.seedIfEmpty(context: w.ctx)
        for name in ["Coffee", "coffee ", "咖啡", "咖啡铺", "Food", "吃饭"] {
            #expect(throws: ShopsEngine.ShopError.duplicateName(name.trimmingCharacters(in: .whitespaces))) {
                try ShopsEngine.create(name: name, iconName: "cup", limit: nil, context: w.ctx)
            }
        }
        #expect(throws: ShopsEngine.ShopError.reservedName("Bank")) {
            try ShopsEngine.create(name: "Bank", iconName: "bank", limit: nil, context: w.ctx)
        }
        #expect(throws: ShopsEngine.ShopError.reservedName("钱庄")) {
            try ShopsEngine.create(name: "钱庄", iconName: "bank", limit: nil, context: w.ctx)
        }
        #expect(throws: ShopsEngine.ShopError.emptyName) {
            try ShopsEngine.create(name: "   ", iconName: "gym", limit: nil, context: w.ctx)
        }
        #expect(throws: ShopsEngine.ShopError.invalidLimit) {
            try ShopsEngine.create(name: "健身", iconName: "gym", limit: 0, context: w.ctx)
        }
        #expect(ShopsEngine.allShops(context: w.ctx).count == 9)
        #expect(w.records.isEmpty)
    }

    @Test func createCanPlaceAfterAShop() throws {
        let w = try E2World(fixture: false)
        defer { w.tearDown() }
        try ShopsEngine.seedIfEmpty(context: w.ctx)
        let (_, record) = try ShopsEngine.create(name: "健身", iconName: "gym", limit: nil,
                                                 placeAfter: try w.shop("Fun"), context: w.ctx)
        #expect(ShopsEngine.openShops(context: w.ctx).map(\.name) ==
                ["Coffee", "Food", "Grocery", "Travel", "Shopping", "Fun", "健身", "Home", "Subs", "Other"])
        try E2UndoReplay.undo(record, context: w.ctx)
        #expect(ShopsEngine.openShops(context: w.ctx).map(\.name) ==
                ["Coffee", "Food", "Grocery", "Travel", "Shopping", "Fun", "Home", "Subs", "Other"])
        #expect(ShopsEngine.allShops(context: w.ctx).map(\.sortOrder) == Array(0..<9))
    }

    // MARK: - 改名

    @Test func renameFollowsEverywhere() throws {
        let w = try E2World()
        defer { w.tearDown() }
        let coffee = try w.shop("Coffee")
        let id = coffee.shopID
        let receiptIDs = Set(w.transactions.filter { $0.category == "Coffee" }.map(\.id))
        let ruleCount = w.rules.filter { $0.category == "Coffee" }.count
        #expect(!receiptIDs.isEmpty)
        #expect(ruleCount == 3)                                         // 星巴克 · Costa · Pret
        #expect(w.statements.contains { $0.lines.contains { $0.shop == "Coffee" } })

        let record = try ShopsEngine.rename(coffee, to: "咖啡馆", context: w.ctx)
        #expect(record.changeKind == .renameShop)
        #expect(coffee.name == "咖啡馆")
        #expect(coffee.systemKey == "coffee")                            // 默认店改名后 systemKey 保留
        #expect(coffee.shopID == id)                                     // 身份不变
        #expect(Set(w.transactions.filter { $0.category == "咖啡馆" }.map(\.id)) == receiptIDs)
        #expect(!w.transactions.contains { $0.category == "Coffee" })
        #expect(w.rules.filter { $0.category == "咖啡馆" }.count == ruleCount)
        #expect(!w.statements.contains { $0.lines.contains { $0.shop == "Coffee" } })
        #expect(w.statements.contains { $0.lines.contains { $0.shop == "咖啡馆" } })
        #expect(ShopNaming.resolve("咖啡馆", context: w.ctx) === coffee)
        let tile = try w.tile("咖啡馆")                                   // 招牌上的数一分不差
        #expect(e2Cents(tile.monthTotal) == 4180)
        #expect(tile.visits == 9)
        #expect(tile.limit == 120)
        #expect(E2Copy.shopName(coffee, lang: "zh-Hans") == "咖啡馆")      // 显示按 name
        #expect(E2Copy.shopName(coffee, lang: "en") == "咖啡馆")
    }

    @Test func renameMovesBillsAndWarranties() throws {
        let w = try E2World()
        defer { w.tearDown() }
        let home = try w.shop("Home")
        let templateCount = w.templates.filter { $0.categoryName == "Home" }.count
        let warrantyCount = w.warranties.filter { $0.shopName == "Home" }.count
        #expect(templateCount == 2)                                      // 房租 · 电费
        #expect(warrantyCount > 0)
        let record = try ShopsEngine.rename(home, to: "房租屋", context: w.ctx)
        #expect(w.templates.filter { $0.categoryName == "房租屋" }.count == templateCount)
        #expect(w.warranties.filter { $0.shopName == "房租屋" }.count == warrantyCount)
        #expect(try w.tile("房租屋").isFixed)
        // 进账模板的 category 是来源键，不跟着动。
        #expect(w.templates.contains { $0.categoryName == IncomeSource.salary.rawValue })

        try E2UndoReplay.undo(record, context: w.ctx)
        #expect(w.templates.filter { $0.categoryName == "Home" }.count == templateCount)
        #expect(w.warranties.filter { $0.shopName == "Home" }.count == warrantyCount)
        #expect(try w.shop("Home").systemKey == "home")
    }

    @Test func renameUndoBringsEverythingBack() throws {
        let w = try E2World()
        defer { w.tearDown() }
        let coffee = try w.shop("Coffee")
        let id = coffee.shopID
        let receiptIDs = Set(w.transactions.filter { $0.category == "Coffee" }.map(\.id))
        let record = try ShopsEngine.rename(coffee, to: "咖啡馆", context: w.ctx)

        try E2UndoReplay.undo(record, context: w.ctx)
        let back = try w.shop("Coffee")
        #expect(back.systemKey == "coffee")
        #expect(back.monthlyLimit == 120)
        #expect(back.sortOrder == 0)
        #expect(back.shopID == id)
        #expect(!ShopsEngine.allShops(context: w.ctx).contains { $0.name == "咖啡馆" })
        #expect(Set(w.transactions.filter { $0.category == "Coffee" }.map(\.id)) == receiptIDs)
        #expect(w.rules.filter { $0.category == "Coffee" }.count == 3)
        // 月结单的行：E5 的撤销执行器认出改名（同一份载荷里 `.restoreCategory` + `.deleteCategory`），一起改回旧名字
        // （原来靠 `ShopsEngine.install()` 登记的补救处理器，T 于 2026-11-09 删掉）。
        #expect(!w.statements.contains { $0.lines.contains { $0.shop == "咖啡馆" } })
        #expect(w.statements.contains { $0.lines.contains { $0.shop == "Coffee" } })
    }

    @Test func renameGuards() throws {
        let w = try E2World()
        defer { w.tearDown() }
        let coffee = try w.shop("Coffee")
        for name in ["Food", "吃饭", "food", "健身", "宠物"] {               // 宠物：关掉的店也占着名字
            #expect(throws: ShopsEngine.ShopError.self) {
                try ShopsEngine.rename(coffee, to: name, context: w.ctx)
            }
        }
        #expect(throws: ShopsEngine.ShopError.unchanged) {
            try ShopsEngine.rename(coffee, to: "Coffee", context: w.ctx)
        }
        #expect(throws: ShopsEngine.ShopError.emptyName) {
            try ShopsEngine.rename(coffee, to: " ", context: w.ctx)
        }
        #expect(throws: ShopsEngine.ShopError.reservedName("Bank")) {
            try ShopsEngine.rename(coffee, to: "Bank", context: w.ctx)
        }
        #expect(coffee.name == "Coffee")
        // 只改大小写是允许的（还是同一家）。
        try ShopsEngine.rename(coffee, to: "coffee", context: w.ctx)
        #expect(coffee.name == "coffee")
        #expect(!w.transactions.contains { $0.category == "Coffee" })
    }

    // MARK: - 合并

    @Test func mergeMovesEveryReceiptAndUndoes() throws {
        let w = try E2World()
        defer { w.tearDown() }
        try MockupFixture.seedAfterKeeperEntry(context: w.ctx, lang: "zh-Hans")
        let coffee = try w.shop("Coffee")
        let food = try w.shop("Food")
        let coffeeIDs = Set(w.transactions.filter { $0.category == "Coffee" }.map(\.id))
        let totalRows = w.transactions.count
        let totalCents = w.transactions.reduce(0) { $0 + e2Cents($1.amount) }

        let preview = ShopsEngine.mergePreview(coffee, into: food, context: w.ctx)
        #expect(preview.receiptCount == coffeeIDs.count)
        #expect(preview.periodVisits == 10)
        #expect(e2Cents(preview.targetPeriodTotal) == 46180)              // 30 屏「吃饭铺变成 £461.80 · 22 次」
        #expect(preview.targetPeriodVisits == 22)
        #expect(preview.voidedLimit == 120)
        #expect(preview.targetLimit == nil)
        #expect(preview.redirectedMerchants.count == 3)

        let log = E2EventLog()
        log.listen()
        let record = try ShopsEngine.merge(coffee, into: food, context: w.ctx)
        #expect(record.changeKind == .mergeShops)
        #expect(record.undoable)
        #expect(log.names.contains("shops"))
        #expect(log.names.contains("limit:Coffee"))
        // 一张不丢
        #expect(w.transactions.count == totalRows)
        #expect(w.transactions.reduce(0) { $0 + e2Cents($1.amount) } == totalCents)
        #expect(!w.transactions.contains { $0.category == "Coffee" })
        #expect(coffeeIDs.isSubset(of: Set(w.transactions.filter { $0.category == "Food" }.map(\.id))))
        // 源店关门、额度作废；规则改指向
        #expect(coffee.isClosed)
        #expect(coffee.closedAt == MockupFixture.now)
        #expect(coffee.monthlyLimit == nil)
        #expect(w.rules.filter { $0.category == "Coffee" }.isEmpty)
        #expect(!ShopsEngine.openShops(context: w.ctx).contains { $0 === coffee })
        let foodTile = try w.tile("Food")
        #expect(e2Cents(foodTile.monthTotal) == 46180)
        #expect(foodTile.visits == 22)
        #expect(foodTile.state == .lit)
        // 载荷的第一刀是搬回去
        guard case .recategorize(let from, let to, let ids)? = record.undoPlan?.ops.first else {
            Issue.record("合并的载荷第一条应是 recategorize")
            return
        }
        #expect(from == "Food")
        #expect(to == "Coffee")
        #expect(Set(ids) == coffeeIDs)

        try E2UndoReplay.undo(record, context: w.ctx)
        #expect(Set(w.transactions.filter { $0.category == "Coffee" }.map(\.id)) == coffeeIDs)
        #expect(!coffee.isClosed)
        #expect(coffee.closedAt == nil)
        #expect(coffee.monthlyLimit == 120)
        #expect(w.rules.filter { $0.category == "Coffee" }.count == 3)
        #expect(e2Cents(try w.tile("Food").monthTotal) == 38800)
        #expect(try w.tile("Food").visits == 12)
        #expect(e2Cents(try w.tile("Coffee").monthTotal) == 7380)
    }

    @Test func mergeGuards() throws {
        let w = try E2World()
        defer { w.tearDown() }
        let coffee = try w.shop("Coffee")
        #expect(throws: ShopsEngine.ShopError.sameShop) {
            try ShopsEngine.merge(coffee, into: coffee, context: w.ctx)
        }
        #expect(throws: ShopsEngine.ShopError.targetClosed) {
            try ShopsEngine.merge(coffee, into: try w.shop("宠物"), context: w.ctx)
        }
        #expect(!coffee.isClosed)
    }

    // MARK: - 关店 / 再开

    @Test func closeAndReopenOnlyFlipTheSign() throws {
        let w = try E2World()
        defer { w.tearDown() }
        let coffee = try w.shop("Coffee")
        let receipts = w.transactions.filter { $0.category == "Coffee" }.count
        let preview = ShopsEngine.closePreview(coffee, context: w.ctx)
        #expect(preview.receiptCount == receipts)
        #expect(preview.limit == 120)
        #expect(preview.ruleMerchants.count == 3)

        let record = try ShopsEngine.close(coffee, context: w.ctx)
        #expect(record.changeKind == .closeShop)
        #expect(coffee.isClosed)
        #expect(coffee.closedAt == MockupFixture.now)
        #expect(coffee.monthlyLimit == 120)
        #expect(coffee.sortOrder == 0)
        #expect(w.transactions.filter { $0.category == "Coffee" }.count == receipts)
        #expect(ShopsEngine.closedShops(context: w.ctx).map(\.name) == ["Coffee", "宠物"])
        #expect(throws: ShopsEngine.ShopError.alreadyClosed) {
            try ShopsEngine.close(coffee, context: w.ctx)
        }

        try E2UndoReplay.undo(record, context: w.ctx)
        #expect(!coffee.isClosed)

        let pets = try w.shop("宠物")
        let reopen = try ShopsEngine.reopen(pets, context: w.ctx)
        #expect(reopen.changeKind == .reopenShop)
        #expect(!pets.isClosed)
        #expect(pets.closedAt == nil)
        #expect(ShopsEngine.openShops(context: w.ctx).contains { $0 === pets })
        #expect(throws: ShopsEngine.ShopError.notClosed) {
            try ShopsEngine.reopen(pets, context: w.ctx)
        }
    }

    // MARK: - 排序

    @Test func reorderWritesSortOrderAndUndoes() throws {
        let w = try E2World()
        defer { w.tearDown() }
        let before = ShopsEngine.openShops(context: w.ctx)
        var moved = before
        let food = moved.remove(at: 3)                                    // 吃饭提起来放到最前（36 屏）
        moved.insert(food, at: 0)
        let record = try ShopsEngine.reorder(moved.map(\.shopID), context: w.ctx)
        #expect(record.changeKind == .reorderShops)
        #expect(ShopsEngine.openShops(context: w.ctx).map(\.name) == moved.map(\.name))
        #expect(StreetEngine.shops(currency: "GBP", context: w.ctx).first?.category.name == "Food")
        #expect(try w.shop("宠物").sortOrder == moved.count)               // 没列到的接在后面

        try E2UndoReplay.undo(record, context: w.ctx)
        #expect(ShopsEngine.openShops(context: w.ctx).map(\.name) == before.map(\.name))

        #expect(throws: ShopsEngine.ShopError.invalidOrder) {
            try ShopsEngine.reorder([UUID()], context: w.ctx)
        }
        #expect(throws: ShopsEngine.ShopError.invalidOrder) {
            try ShopsEngine.reorder([food.shopID, food.shopID], context: w.ctx)
        }
        #expect(throws: ShopsEngine.ShopError.unchanged) {
            try ShopsEngine.reorder(before.map(\.shopID), context: w.ctx)
        }
    }

    // MARK: - 定额度

    @Test func setLimitIsUndoableAndPostsLimitChanged() throws {
        let w = try E2World()
        defer { w.tearDown() }
        let food = try w.shop("Food")
        let log = E2EventLog()
        log.listen()

        let set = try ShopsEngine.setLimit(food, amount: 400, context: w.ctx)
        #expect(set.changeKind == .setLimit)
        #expect(food.monthlyLimit == 400)
        #expect(log.names == ["limit:Food"])
        let status = try #require(PowerEngine.shopStatus(shopID: food.shopID, context: w.ctx))
        #expect(e2Cents(status.left) == 1200)                             // 400 − 388
        #expect(status.state == .low)

        let change = try ShopsEngine.setLimit(food, amount: 500, actor: .keeper, context: w.ctx)
        #expect(change.changeActor == .keeper)
        #expect(change.titleZh.hasPrefix("改额度"))
        let off = try ShopsEngine.setLimit(food, amount: nil, context: w.ctx)
        #expect(off.changeKind == .removeLimit)
        #expect(food.monthlyLimit == nil)

        try E2UndoReplay.undo(off, context: w.ctx)
        #expect(food.monthlyLimit == 500)
        try E2UndoReplay.undo(change, context: w.ctx)
        #expect(food.monthlyLimit == 400)
        try E2UndoReplay.undo(set, context: w.ctx)
        #expect(food.monthlyLimit == nil)

        #expect(throws: ShopsEngine.ShopError.unchanged) {
            try ShopsEngine.setLimit(food, amount: nil, context: w.ctx)
        }
        #expect(throws: ShopsEngine.ShopError.invalidLimit) {
            try ShopsEngine.setLimit(food, amount: -1, context: w.ctx)
        }
    }

    // MARK: - 什么算店

    @Test func streetShopsExcludeBankAndIncomeRows() throws {
        let w = try E2World(fixture: false)
        defer { w.tearDown() }
        try ShopsEngine.seedIfEmpty(context: w.ctx)
        w.ctx.insert(TransactionCategory(name: DefaultShops.bankCategoryName, sortOrder: 20))
        w.ctx.insert(TransactionCategory(name: IncomeSource.interest.rawValue, sortOrder: 21))
        try w.ctx.save()
        #expect(ShopsEngine.openShops(context: w.ctx).count == 9)
        #expect(ShopsEngine.allShops(context: w.ctx).count == 11)
    }
}
