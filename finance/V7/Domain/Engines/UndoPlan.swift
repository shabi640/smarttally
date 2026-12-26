//
//  UndoPlan.swift
//  finance · v7 基础件（P0-C1，契约 §1.5）
//
//  回执的逆操作载荷：`ChangeRecord.payload = JSONEncoder().encode(UndoPlan)`。执行器在 E5 的
//  `HistoryEngine+Undo.swift`；这里只定义形状 + 九种快照。
//
//  快照口径（九个一样）：字段 = 对应模型的**全部**存储字段（含 id）；
//  · `init(_ model:)` 抄一份；
//  · `apply(to:)` 逐字段写回（含 id —— 调用方按 id / name 找到的那一行，写回同一个 id 是无操作）；
//  · `insert(into:)` 用快照建一行并保留原 id（「删掉的整行回来」）。
//  ⚠️ 给模型加字段时，三处一起加，并让 `UndoPlanTests` 的「init → insert → 字段相等」覆盖到。
//

import Foundation
import SwiftData

struct UndoPlan: Codable {
    var ops: [UndoOp]

    init(ops: [UndoOp]) { self.ops = ops }
    init(_ ops: UndoOp...) { self.ops = ops }
}

enum UndoOp: Codable {
    case restoreTransaction(TransactionSnapshot)      // 删掉的整行回来（同 id）
    case deleteTransaction(id: UUID)
    case patchTransaction(before: TransactionSnapshot) // 整行字段回到 before（按 id 找）
    case restoreCategory(CategorySnapshot)
    case patchCategory(before: CategorySnapshot)       // 按 name 找
    case deleteCategory(name: String)
    case recategorize(fromShop: String, toShop: String, receiptIDs: [UUID])
    case restoreDayClose(DayCloseSnapshot)
    case deleteDayClose(dayKey: String)
    case revokeAwards([UUID])
    case restoreAwards([UUID])
    case restorePowerPlan(PowerPlanSnapshot?)          // nil = 当时没有计划
    case restoreRule(RuleSnapshot); case deleteRule(id: UUID); case patchRule(before: RuleSnapshot)
    case restoreTemplate(TemplateSnapshot); case deleteTemplate(id: UUID); case patchTemplate(before: TemplateSnapshot)
    case restoreVaultGoal(VaultGoalSnapshot); case deleteVaultGoal(id: UUID); case patchVaultGoal(before: VaultGoalSnapshot)
    case restoreWarranty(WarrantySnapshot); case deleteWarranty(id: UUID); case patchWarranty(before: WarrantySnapshot)
    /// 小票后加照片时顺手补给保修件的那一格（1.1，`ReceiptWriter.editPhoto`）：只在保修件这一格**现在还是 `after`**（当时写进去的那张）时才退回 `before`；
    /// 之后被别处换过 / 去掉了就不动它（不拿整份快照写回去，免得带走保修件之后的别的改动）。旧版本记下的载荷里没有这一种，照样解得开。
    case patchWarrantyPhoto(id: UUID, after: String?, before: String?)
    case restoreItemState(ItemStateSnapshot)
    case setBillingDay(Int)
    /// 改名 / 合并的逆向：把 MonthStatement.linesJSON 里的店名从 from 改回 to（E2 提出，E5 实现）
    case renameStatementLines(from: String, to: String)
    case custom(kind: String, json: String)
}

// MARK: - 1. 小票

struct TransactionSnapshot: Codable, Hashable {
    var id: UUID
    var amount: Double
    var currencyCode: String
    var merchant: String
    var date: Date
    var category: String
    var createdAt: Date
    var latitude: Double?
    var longitude: Double?
    var locationName: String?
    var cardName: String?
    var note: String?
    var entryKind: String?
    var settledAt: Date?
    var accountName: String?
    var project: String?
    var quantity: Double?
    var unit: String?
    var splitTag: String?
    var taxTag: String?
    var warrantyUntil: Date?
    var splitSourceID: UUID?
    var isOnline: Bool
    var photoFileName: String?
    var serialNumber: String?
    var vaultGoalID: UUID?
    var source: String?
    // R3（2026-11-09）加的两格。⚠️ 必须是可选类型：合成的 Decodable 对可选属性用 decodeIfPresent ——
    // 这两格出现之前记下的回执载荷（`ChangeRecord.payload`）与 JSON 备份里没有这两个键，照样解得开（解成 nil）。
    var billID: UUID?
    var taxNote: String?
    // S3（2026-11-12）加的两格（别人付的 AA 的一共 / 几个人）。同样必须是可选类型：之前记下的回执载荷与备份里没有这两个键，解成 nil。
    var splitTotal: Double?
    var splitPeople: Int?

    init(_ m: Transaction) {
        id = m.id; amount = m.amount; currencyCode = m.currencyCode; merchant = m.merchant
        date = m.date; category = m.category; createdAt = m.createdAt
        latitude = m.latitude; longitude = m.longitude; locationName = m.locationName; cardName = m.cardName
        note = m.note; entryKind = m.entryKind; settledAt = m.settledAt; accountName = m.accountName
        project = m.project; quantity = m.quantity; unit = m.unit
        splitTag = m.splitTag; taxTag = m.taxTag; warrantyUntil = m.warrantyUntil; splitSourceID = m.splitSourceID
        isOnline = m.isOnline; photoFileName = m.photoFileName; serialNumber = m.serialNumber
        vaultGoalID = m.vaultGoalID; source = m.source
        billID = m.billID; taxNote = m.taxNote
        splitTotal = m.splitTotal; splitPeople = m.splitPeople
    }

    func apply(to m: Transaction) {
        m.id = id; m.amount = amount; m.currencyCode = currencyCode; m.merchant = merchant
        m.date = date; m.category = category; m.createdAt = createdAt
        m.latitude = latitude; m.longitude = longitude; m.locationName = locationName; m.cardName = cardName
        m.note = note; m.entryKind = entryKind; m.settledAt = settledAt; m.accountName = accountName
        m.project = project; m.quantity = quantity; m.unit = unit
        m.splitTag = splitTag; m.taxTag = taxTag; m.warrantyUntil = warrantyUntil; m.splitSourceID = splitSourceID
        m.isOnline = isOnline; m.photoFileName = photoFileName; m.serialNumber = serialNumber
        m.vaultGoalID = vaultGoalID; m.source = source
        m.billID = billID; m.taxNote = taxNote
        m.splitTotal = splitTotal; m.splitPeople = splitPeople
    }

    @discardableResult
    func insert(into context: ModelContext) -> Transaction {
        let m = Transaction(amount: amount, merchant: merchant, date: date)
        apply(to: m)
        context.insert(m)
        return m
    }
}

// MARK: - 2. 店（身份是 id；restoreCategory / deleteCategory 按 name 操作——改名的撤销见 E5）

struct CategorySnapshot: Codable, Hashable {
    var id: UUID
    var name: String
    var systemKey: String?
    var iconName: String
    var sortOrder: Int
    var isClosed: Bool
    var closedAt: Date?
    var monthlyLimit: Double?
    var isUserCreated: Bool
    var createdAt: Date

    init(_ m: TransactionCategory) {
        id = m.id; name = m.name; systemKey = m.systemKey; iconName = m.iconName; sortOrder = m.sortOrder
        isClosed = m.isClosed; closedAt = m.closedAt; monthlyLimit = m.monthlyLimit
        isUserCreated = m.isUserCreated; createdAt = m.createdAt
    }

    func apply(to m: TransactionCategory) {
        m.id = id; m.name = name; m.systemKey = systemKey; m.iconName = iconName; m.sortOrder = sortOrder
        m.isClosed = isClosed; m.closedAt = closedAt; m.monthlyLimit = monthlyLimit
        m.isUserCreated = isUserCreated; m.createdAt = createdAt
    }

    @discardableResult
    func insert(into context: ModelContext) -> TransactionCategory {
        let m = TransactionCategory(id: id, name: name)
        apply(to: m)
        context.insert(m)
        return m
    }
}

// MARK: - 3. 日结单

struct DayCloseSnapshot: Codable, Hashable {
    var id: UUID
    var dayKey: String
    var closedAt: Date
    var isLate: Bool
    var receiptCount: Int
    var totalsJSON: String
    var powerLeft: Double?
    var sealAwardID: UUID?

    init(_ m: DayClose) {
        id = m.id; dayKey = m.dayKey; closedAt = m.closedAt; isLate = m.isLate
        receiptCount = m.receiptCount; totalsJSON = m.totalsJSON; powerLeft = m.powerLeft; sealAwardID = m.sealAwardID
    }

    func apply(to m: DayClose) {
        m.id = id; m.dayKey = dayKey; m.closedAt = closedAt; m.isLate = isLate
        m.receiptCount = receiptCount; m.totalsJSON = totalsJSON; m.powerLeft = powerLeft; m.sealAwardID = sealAwardID
    }

    @discardableResult
    func insert(into context: ModelContext) -> DayClose {
        let m = DayClose(dayKey: dayKey)
        apply(to: m)
        context.insert(m)
        return m
    }
}

// MARK: - 4. 电力

struct PowerPlanSnapshot: Codable, Hashable {
    var id: UUID
    var periodKey: String
    var currencyCode: String
    var amount: Double
    var setAt: Date
    var setBy: String
    var removedAt: Date?

    init(_ m: PowerPlan) {
        id = m.id; periodKey = m.periodKey; currencyCode = m.currencyCode; amount = m.amount
        setAt = m.setAt; setBy = m.setBy; removedAt = m.removedAt
    }

    func apply(to m: PowerPlan) {
        m.id = id; m.periodKey = periodKey; m.currencyCode = currencyCode; m.amount = amount
        m.setAt = setAt; m.setBy = setBy; m.removedAt = removedAt
    }

    @discardableResult
    func insert(into context: ModelContext) -> PowerPlan {
        let m = PowerPlan(periodKey: periodKey, currencyCode: currencyCode, amount: amount)
        apply(to: m)
        context.insert(m)
        return m
    }
}

// MARK: - 5. 掌柜的规则

struct RuleSnapshot: Codable, Hashable {
    var id: UUID
    var merchantKeyword: String
    var category: String
    var isUserDefined: Bool
    var createdAt: Date
    var hitCount: Int

    init(_ m: CategoryRule) {
        id = m.id; merchantKeyword = m.merchantKeyword; category = m.category
        isUserDefined = m.isUserDefined; createdAt = m.createdAt; hitCount = m.hitCount
    }

    /// 把快照写回规则。`keepingHitCount: true` = 不动现在的「用过几次」（撤销「改规则 / 合并店 / 关店改指向」时用：
    /// 快照之后规则又被记账用过几次，那些是真发生过的事，不该跟着改动一起倒回去）；
    /// 默认（false）= 连用过几次一起写回 —— 只给「规则已经没了、重建」那一支（`insert(into:)`：规则被删期间它不存在，没有新用过）。
    func apply(to m: CategoryRule, keepingHitCount: Bool = false) {
        m.id = id; m.merchantKeyword = merchantKeyword; m.category = category
        m.isUserDefined = isUserDefined; m.createdAt = createdAt
        if !keepingHitCount { m.hitCount = hitCount }
    }

    @discardableResult
    func insert(into context: ModelContext) -> CategoryRule {
        let m = CategoryRule(merchantKeyword: merchantKeyword, category: category)
        apply(to: m)
        context.insert(m)
        return m
    }
}

// MARK: - 6. 固定账单 / 自动进账

struct TemplateSnapshot: Codable, Hashable {
    var id: UUID
    var merchant: String
    var amount: Double
    var currency: String
    var categoryName: String?
    var period: String
    var nextDueDate: Date
    var isActive: Bool
    var anchorDay: Int
    var entryKind: String?
    var accountName: String?
    var askFirst: Bool
    var lastPostedAt: Date?
    var skippedPeriodKey: String?
    var note: String?
    var countsInPower: Bool = false   // 28 屏「算进电力」（总控 11-09 补；给默认值让旧载荷也能解码）

    init(_ m: RecurringTemplate) {
        id = m.id; merchant = m.merchant; amount = m.amount; currency = m.currency
        categoryName = m.categoryName; period = m.period; nextDueDate = m.nextDueDate; isActive = m.isActive
        anchorDay = m.anchorDay; entryKind = m.entryKind; accountName = m.accountName
        askFirst = m.askFirst; lastPostedAt = m.lastPostedAt; skippedPeriodKey = m.skippedPeriodKey; note = m.note
        countsInPower = m.countsInPower
    }

    func apply(to m: RecurringTemplate) {
        m.id = id; m.merchant = merchant; m.amount = amount; m.currency = currency
        m.categoryName = categoryName; m.period = period; m.nextDueDate = nextDueDate; m.isActive = isActive
        m.anchorDay = anchorDay; m.entryKind = entryKind; m.accountName = accountName
        m.askFirst = askFirst; m.lastPostedAt = lastPostedAt; m.skippedPeriodKey = skippedPeriodKey; m.note = note
        m.countsInPower = countsInPower
    }

    @discardableResult
    func insert(into context: ModelContext) -> RecurringTemplate {
        let m = RecurringTemplate(merchant: merchant, amount: amount, currency: currency,
                                  period: period, nextDueDate: nextDueDate)
        apply(to: m)
        context.insert(m)
        return m
    }
}

// MARK: - 7. 金库目标

struct VaultGoalSnapshot: Codable, Hashable {
    var id: UUID
    var name: String
    var target: Double
    var currencyCode: String
    var deadline: Date?
    var autoSaveAmount: Double?
    var sortOrder: Int
    var createdAt: Date
    var completedAt: Date?
    var archivedAt: Date?

    init(_ m: VaultGoal) {
        id = m.id; name = m.name; target = m.target; currencyCode = m.currencyCode; deadline = m.deadline
        autoSaveAmount = m.autoSaveAmount; sortOrder = m.sortOrder; createdAt = m.createdAt
        completedAt = m.completedAt; archivedAt = m.archivedAt
    }

    func apply(to m: VaultGoal) {
        m.id = id; m.name = name; m.target = target; m.currencyCode = currencyCode; m.deadline = deadline
        m.autoSaveAmount = autoSaveAmount; m.sortOrder = sortOrder; m.createdAt = createdAt
        m.completedAt = completedAt; m.archivedAt = archivedAt
    }

    @discardableResult
    func insert(into context: ModelContext) -> VaultGoal {
        let m = VaultGoal(name: name, target: target, currencyCode: currencyCode)
        apply(to: m)
        context.insert(m)
        return m
    }
}

// MARK: - 8. 保修柜

struct WarrantySnapshot: Codable, Hashable {
    var id: UUID
    var name: String
    var boughtOn: Date
    var until: Date
    var serialNumber: String?
    var photoFileName: String?
    var transactionID: UUID?
    var shopName: String?
    var price: Double?
    var currencyCode: String?
    var remindAt: Date?
    var archivedAt: Date?
    var createdAt: Date

    init(_ m: WarrantyItem) {
        id = m.id; name = m.name; boughtOn = m.boughtOn; until = m.until; serialNumber = m.serialNumber
        photoFileName = m.photoFileName; transactionID = m.transactionID; shopName = m.shopName; price = m.price
        currencyCode = m.currencyCode; remindAt = m.remindAt; archivedAt = m.archivedAt; createdAt = m.createdAt
    }

    func apply(to m: WarrantyItem) {
        m.id = id; m.name = name; m.boughtOn = boughtOn; m.until = until; m.serialNumber = serialNumber
        m.photoFileName = photoFileName; m.transactionID = transactionID; m.shopName = shopName; m.price = price
        m.currencyCode = currencyCode; m.remindAt = remindAt; m.archivedAt = archivedAt; m.createdAt = createdAt
    }

    @discardableResult
    func insert(into context: ModelContext) -> WarrantyItem {
        let m = WarrantyItem(name: name, boughtOn: boughtOn, until: until)
        apply(to: m)
        context.insert(m)
        return m
    }
}

// MARK: - 9. 街上的东西

struct ItemStateSnapshot: Codable, Hashable {
    var id: UUID
    var itemID: String
    var ownedAt: Date?
    var monthKey: String?
    var litSegments: Int
    var slot: String?
    var updatedAt: Date

    init(_ m: StreetItemState) {
        id = m.id; itemID = m.itemID; ownedAt = m.ownedAt; monthKey = m.monthKey
        litSegments = m.litSegments; slot = m.slot; updatedAt = m.updatedAt
    }

    func apply(to m: StreetItemState) {
        m.id = id; m.itemID = itemID; m.ownedAt = ownedAt; m.monthKey = monthKey
        m.litSegments = litSegments; m.slot = slot; m.updatedAt = updatedAt
    }

    @discardableResult
    func insert(into context: ModelContext) -> StreetItemState {
        let m = StreetItemState(itemID: itemID)
        apply(to: m)
        context.insert(m)
        return m
    }
}
