//
//  CategoryManagementTests.swift
//  financeTests
//
//  钉住分类的**改名（含合并）/ 删除 / 新建**，也就是 `TransactionManager` 那一段
//  「分类管理」的全部语义。
//
//  为什么值得单开一个文件：分类名在库里是**裸字符串**，同一个名字被抄在四处 ——
//  分类行 `TransactionCategory.name`、每笔账 `Transaction.category`、
//  每条规则 `CategoryRule.category`、每个周期账模板 `RecurringTemplate.categoryName`。
//  只改分类行会把账本**裂成两套桶**（老账「餐饮」、新账「吃饭」），而全 App 的
//  概览卡 / 分析页 / 日历 / 回顾页都是按**字符串**分组的 —— 裂开之后同一类钱变成两行，
//  且 App 里没有任何界面能把它们合回去。这是这一族功能唯一的雷，所以这里的判据
//  不是「改名成功了吗」，而是**「四处是不是一起改的、有没有漏一处」**。
//
//  四条不变量（交办点名的那四条，各自一节）：
//   ① 改名前后 `Transaction` 的**行数与每一笔的金额/币种/商户/日期逐字节不变**，
//      且不留孤儿规则（没有任何规则指向词表里不存在的分类）。
//   ② 合并 fuzz：随机账本 + 随机合并序列之后，每笔账恰好属于**一个**分类
//      （它的分类名要么在词表里、要么是哨兵），规则表无重复键。
//   ③ 删除之后**全表扫描**：库里没有任何裸字符串还指向那个旧名字。
//   ④ 幂等：同名改名零副作用。
//
//  外加一条**结构测试**（`schemaStringColumnsAreAccountedFor`）：它把 schema 里
//  **全部 String 列**逐个点名。任何人往任何一张表加一个新的字符串列，这条就会变红 ——
//  逼他回来回答一句「这一列存不存分类名」。本仓「一个判据两个副本」已经现形七次，
//  而改名漏掉一处**不会编译报错、不会有任何别的测试变红**，只会在几个月后让账本裂开。
//

import Testing
import Foundation
import SwiftData
@testable import finance

// MARK: - 脚手架

/// 内存容器 + 当前 schema。每次调用都是一个全新的「空库」。
@MainActor
private func makeManager() throws -> TransactionManager {
    let schema = Schema(versionedSchema: StreetSchemaV1.self)
    let container = try ModelContainer(
        for: schema,
        configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    return TransactionManager(context: ModelContext(container))
}

/// 一笔账的**内容签名**（不含分类）—— 不变量① 的「逐字节不变」就是拿它比的。
private func signature(_ t: Transaction) -> String {
    [t.id.uuidString,
     String(t.amount.bitPattern),                    // 位模式：比 == 更严，NaN/-0 也分得开
     t.currencyCode,
     t.merchant,
     String(t.date.timeIntervalSinceReferenceDate.bitPattern),
     String(t.createdAt.timeIntervalSinceReferenceDate.bitPattern),
     t.cardName ?? "-"].joined(separator: "\u{1F}")
}

@MainActor
private func ledgerSignature(_ m: TransactionManager) throws -> [String] {
    try m.context.fetch(FetchDescriptor<Transaction>()).map(signature).sorted()
}

/// 账本一致性：每笔账的分类要么在词表里（折叠键相等）、要么是哨兵；
/// 每条规则的分类都在词表里（**无孤儿规则**）；规则表没有重复键。
@MainActor
private func assertCoherent(_ m: TransactionManager,
                            _ comment: Comment,
                            sourceLocation: SourceLocation = #_sourceLocation) throws {
    let known = Set(m.getAllCategoryNames().map(TransactionManager.categoryFoldKey))
    for t in try m.context.fetch(FetchDescriptor<Transaction>()) {
        let key = TransactionManager.categoryFoldKey(t.category)
        #expect(key == "uncategorized" || known.contains(key),
                comment, sourceLocation: sourceLocation)
    }
    for r in m.allRules() {
        #expect(known.contains(TransactionManager.categoryFoldKey(r.category)),
                comment, sourceLocation: sourceLocation)
    }
    let keywords = m.allRules().map(\.merchantKeyword)
    #expect(Set(keywords).count == keywords.count, comment, sourceLocation: sourceLocation)
}

/// 播一个小账本：三个分类、六笔账、三条规则、两个模板。
@MainActor
private func seedLedger(_ m: TransactionManager) throws {
    _ = try m.createCategory(named: "餐饮")
    _ = try m.createCategory(named: "日用")
    _ = try m.createCategory(named: "交通")

    try m.saveTransaction(amount: 12.50, currency: "GBP", merchant: "Pret", category: "餐饮")
    try m.saveTransaction(amount: 3.20, currency: "GBP", merchant: "Greggs", category: "餐饮")
    try m.saveTransaction(amount: 41.00, currency: "EUR", merchant: "Lidl", category: "日用")
    try m.saveTransaction(amount: -9.99, currency: "GBP", merchant: "Amazon", category: "日用")
    try m.saveTransaction(amount: 2.80, currency: "GBP", merchant: "TfL", category: "交通")
    try m.saveTransaction(amount: 7.00, currency: "GBP", merchant: "Ryanair", category: "交通")

    try m.upsertRule(merchant: "Pret", category: "餐饮")
    try m.upsertRule(merchant: "Lidl", category: "日用")
    try m.upsertRule(merchant: "TfL", category: "交通")

    try m.addTemplate(merchant: "Netflix", amount: 10.99, currency: "GBP",
                      categoryName: "餐饮", period: RecurringTemplate.periodMonthly,
                      nextDueDate: Date())
    try m.addTemplate(merchant: "Rent", amount: 900, currency: "GBP",
                      categoryName: "日用", period: RecurringTemplate.periodMonthly,
                      nextDueDate: Date())
}

// MARK: - 结构测试：schema 里的每一根字符串列都必须被点过名

@MainActor
struct CategorySchemaInventoryTests {

    /// ⭐ **这条是「有人又加了一个存分类名的地方就会红」的那条测试。**
    ///
    /// 判据刻意**不是**「名字里带 categ 的列都被覆盖了」—— 那种判据挡不住
    /// `RecurringTemplate.fallbackBucket` 这种起了别的名字的新列。所以这里把 schema 里
    /// **全部 String / String? 列**逐个列出来，一个不落，各自写明「是不是分类名」。
    /// 加任何一根新字符串列都会让这条红掉，而红掉时该做的事只有一件：
    /// 回 `TransactionManager` 的「分类管理」段，回答「改名要不要一起改它」。
    ///
    /// ⛔ 别把它改成「只检查已知的那几列」—— 那样它就再也不会红了。
    @Test("schema 里的每一根字符串列都被点过名（新增一列必红）")
    func schemaStringColumnsAreAccountedFor() {
        /// 「实体名.列名」 → 这一列存不存**分类名**。
        let inventory: [String: Bool] = [
            // ✅ 存分类名的四处 —— `renameCategory` / `deleteCategory` 必须一起改写。
            "TransactionCategory.name": true,
            "Transaction.category": true,
            "CategoryRule.category": true,
            "RecurringTemplate.categoryName": true,
            // ❌ 其余字符串列，逐个交代它们**不是**分类名。
            "Transaction.currencyCode": false,
            "Transaction.merchant": false,
            "Transaction.locationName": false,
            "Transaction.cardName": false,
            // 备注（V4，2026-08-17）：**不是分类名**，改名/删除分类一个字节都不许碰它。
            // ⭐ 这条测试当时真的红了（12 → 13 列），红掉时该回答的问题就是这一句：
            // 备注是用户写给自己的自由文本，里面写着「餐饮」两个字也纯属巧合 ——
            // 拿分类改名去改写它就是**篡改用户写的话**。
            "Transaction.note": false,
            // ⭐⭐ V5（2026-08-18 轮 R-L）四根新字符串列。这条测试**第二次真的红了**
            // （13 → 17 列），下面四行就是红掉时逐列回答的那四句话。
            //
            // 资金流动档位（`LedgerEntryKind` 的 rawValue）：**不是分类名**，是**封闭词表**。
            // ⛔ 改名/删除分类一个字节都不许碰它 —— 反过来也成立：用户把某个分类改名成
            // 「topUp」也不会让那些账变成充值（这一列的值只由 `LedgerEntryKind` 的 rawValue 产生）。
            // ⚠️ 它同时是全 App「算不算进合计」的唯一语义载体，所以它的值域纪律比
            // 分类严得多：分类是用户可以随便写的数据行，这一列不是。
            "Transaction.entryKind": false,
            // 储值账户名：**不是分类名**，是本轮唯一新增的**裸字符串维度**（论证写在
            // `Transaction.accountName` 上：为什么不能复用 merchant）。
            // ⚠️⚠️ 「改名要不要一起改它」的答案是 **不**（分类改名与账户改名是两件事），
            // 但**账户自己的改名**是一笔在案的 S2 债：没有账户表 → 改名 = 按值批量改写这一列，
            // 范式照 `recategorizeMerchantHistory`。R-M 落账户界面时兑现，⛔ 别到那时才想起来。
            "Transaction.accountName": false,
            // 项目 / 行程容器（休眠字段）：不是分类名。⚠️ 它与分类是**正交**的两维
            // （「这次装修」× 「日用/家电/人工」），⛔ 别哪天把它做成「第二套分类」。
            "Transaction.project": false,
            // 计量单位（休眠字段）：不是分类名，也**不是币种**——
            // ⛔ 它绝不许流进任何一个金额出口（碑在 `Transaction.quantity` 上）。
            "Transaction.unit": false,
            "CategoryRule.merchantKeyword": false,
            "RecurringTemplate.merchant": false,
            "RecurringTemplate.currency": false,
            "RecurringTemplate.period": false,
            // ⭐⭐ V6（2026-08-19 轮 R-R）新增的那一根。这条测试**第三次真的红了**
            // （17 → 18 列），下面这句就是红掉时回答的那句话。
            //
            // 周期账模板的资金流动档位（`LedgerEntryKind` 的 rawValue）：**不是分类名**，
            // 是**封闭词表**——判据与 `Transaction.entryKind` 那一行逐字相同：
            // ⛔ 改名/删除分类一个字节都不许碰它；反过来也成立，用户把某个分类改名成
            // 「topUp」不会让那条模板变成充值（这一列的值只由 `LedgerEntryKind` 的
            // rawValue 产生，写入口是 `addTemplate` / `updateTemplate` / `importSnapshot`）。
            // ⚠️ 顺带回答另一个必然会被问的问题：**`RecurringTemplate.categoryName` 仍然
            // 是分类名**（下面那条 `#expect` 里那四处一个不少）—— 档位与分类是正交两维，
            // 一条「充值」模板照样有它自己的分类。
            "RecurringTemplate.entryKind": false,
            // ⭐⭐ V7（2026-08-19 轮 R-AA）新增的两根字符串列。这条测试**第四次真的红了**
            // （18 → 20 列），下面两句就是红掉时回答的那两句话。
            //
            // 共享/分摊标：**不是分类名**，值是分组名的位置（首版只有契约值 `shared`）。
            // ⛔ 改名/删除分类一个字节都不许碰它 —— 「共享」与分类是正交两维
            // （一笔共享的餐饮照样是餐饮）。
            "Transaction.splitTag": false,
            // 税务标：**不是分类名**，值是契约值 `tax`。同上，正交两维 ——
            // ⛔ 哪天也别把它做成「第二套分类」（同 project 那句碑）。
            "Transaction.taxTag": false,
            // ⭐⭐ V8（2026-09-01 方案三 P2 W2）新增的那一根。这条测试**第五次真的红了**
            // （20 → 21 列），下面这句就是红掉时回答的那句话。
            //
            // 周期账模板的储值卡名：**不是分类名**，判据与 `Transaction.accountName`
            // 那一行**逐字相同** —— 它就是同一个裸字符串维度在模板表上的那一格
            //（到期入账时由 `logDueTemplate` 原样带进那一笔账）。
            // ⛔ 改名/删除**分类**一个字节都不许碰它；反过来也成立，把某个分类改名成
            // 「健身卡」不会让哪条模板变成给健身卡充值。
            // ⚠️ 那笔在案的 S2 债（**账户自己的改名** = 按值批量改写这一列）从今天起
            //   **多了一处要改**：账户表仍然不存在，而卡名现在住在两张表上
            //   （`Transaction.accountName` + 这一根）。⛔ 兑现那笔债时别只改交易表 ——
            //   只改一半的表现是「卡改了名，下个月周期账又把旧名字写回来」。
            "RecurringTemplate.accountName": false,
            // ⭐⭐ v7（StreetSchemaV1，2026-11-09 T 对账）。这条测试**第六次真的红了**（21 → 65 列：C1 加了九张表、
            // 老四张表各添了几格）。逐列回答「它存不存店名（= 分类名）」：
            //
            // ✅ 存店名的两处新列 —— v7 的改名走 `ShopsEngine.rename`（E2），它连同这两处一起改写
            //    （回执载荷里是 `.patchWarranty` 与月结单行；撤销由 E5 执行器原样退回）：
            "WarrantyItem.shopName": true,           // 保修柜一件东西挂在哪家店（67 / 68 屏）
            "MonthStatement.linesJSON": true,        // 月结单逐店那几行（`Line.shop`），11 屏
            // ❌ 其余新列都不是店名：
            "Transaction.source": false,             // 来源（快捷指令 / 掌柜 / 账单 …），封闭词表
            "Transaction.photoFileName": false,      // 鞋盒附图文件名
            "Transaction.serialNumber": false,       // 保修用的序列号（用户写的自由文本）
            "Transaction.taxNote": false,            // 报税备注（R3 加的自由文本，不是店名）
            "TransactionCategory.systemKey": false,  // 默认店的稳定身份（eat coffee …）—— 改名⛔ 不动它
            "TransactionCategory.iconName": false,   // ST 图标名
            "RecurringTemplate.note": false,         // 账单备注（用户写的话，同 Transaction.note 的理由）
            "RecurringTemplate.skippedPeriodKey": false,  // 跳过的那一期（yyyy-MM）
            "Award.kind": false, "Award.dayKey": false, "Award.periodKey": false,
            "DayClose.dayKey": false,
            "DayClose.totalsJSON": false,            // 按币种的合计（没有店名）
            "MonthStatement.periodKey": false, "MonthStatement.currencyCode": false,
            "MonthStatement.remark": false,          // 月结单末尾那句评语（模型写的散文；改名不改写 —— 同 note）
            "PowerPlan.periodKey": false, "PowerPlan.currencyCode": false, "PowerPlan.setBy": false,
            "BulletinTask.weekKey": false, "BulletinTask.templateKey": false, "BulletinTask.rewardItemID": false,
            // 告示的标题 / 说明是生成那一刻的文案快照（可能提到店名，但那是散文，⛔ 不是店名列 —— 同 note）。
            "BulletinTask.titleZh": false, "BulletinTask.titleEn": false,
            "BulletinTask.detailZh": false, "BulletinTask.detailEn": false,
            "StreetItemState.itemID": false, "StreetItemState.slot": false, "StreetItemState.monthKey": false,
            // 回执：标题 / 详情是那一刻的文案快照（历史记录，⛔ 不随改名改写）；两份 JSON 是 UUID 列表。
            "ChangeRecord.kind": false, "ChangeRecord.actor": false,
            "ChangeRecord.titleZh": false, "ChangeRecord.titleEn": false,
            "ChangeRecord.detailZh": false, "ChangeRecord.detailEn": false,
            "ChangeRecord.entityIDsJSON": false, "ChangeRecord.awardIDsJSON": false,
            "VaultGoal.name": false, "VaultGoal.currencyCode": false,   // 金库目标名（不是店）
            "WarrantyItem.name": false, "WarrantyItem.serialNumber": false,
            "WarrantyItem.photoFileName": false, "WarrantyItem.currencyCode": false,
        ]

        let schema = Schema(versionedSchema: StreetSchemaV1.self)
        var found: Set<String> = []
        for entity in schema.entities {
            for attribute in entity.attributes
            where attribute.valueType == String.self || attribute.valueType == String?.self {
                found.insert("\(entity.name).\(attribute.name)")
            }
        }

        let known = Set(inventory.keys)
        // 新增的列（清单里没有）—— 必须回去回答「它存不存分类名」。
        #expect(found.subtracting(known).isEmpty,
                "schema 里出现了清单外的字符串列：\(found.subtracting(known).sorted())")
        // 删掉/改名的列（清单里有、schema 里没了）—— 清单也得跟着改，别留假名单。
        #expect(known.subtracting(found).isEmpty,
                "清单里有 schema 里已经不存在的列：\(known.subtracting(found).sorted())")
        // 存店名的地方一处不多一处不少：1.0 的四处 + v7 的两处（保修件、月结单行）。
        // ⚠️ 1.0 的 `TransactionManager.renameCategory` / `deleteCategory` 只改写前四处 —— v7 的店改名 / 关店走
        //    `ShopsEngine`（E2），六处都管；`renameCategory` 在 v7 里没有界面入口（T-NOTES ⑤ 记了这条差异）。
        #expect(Set(inventory.filter(\.value).keys) == [
            "TransactionCategory.name", "Transaction.category",
            "CategoryRule.category", "RecurringTemplate.categoryName",
            "WarrantyItem.shopName", "MonthStatement.linesJSON",
        ])
    }
}

// MARK: - 不变量① 改名不动账的内容，也不留孤儿规则

@MainActor
struct CategoryRenameTests {

    @Test("改名：四处一起改 —— 账 / 规则 / 模板 / 词表")
    func renameRewritesAllFourPlaces() throws {
        let m = try makeManager()
        try seedLedger(m)

        let plan = try m.renameCategory(from: "餐饮", to: "吃饭")
        #expect(plan.isMerge == false)
        #expect(plan.landingName == "吃饭")
        #expect(plan.transactionCount == 2)
        #expect(plan.ruleCount == 1)
        #expect(plan.templateCount == 1)

        // ① 词表：旧名消失、新名出现，总数不变。
        let names = m.getAllCategoryNames()
        #expect(names.contains("吃饭"))
        #expect(!names.contains("餐饮"))
        #expect(names.count == 3)
        // ② 账
        let txs = try m.context.fetch(FetchDescriptor<Transaction>())
        #expect(txs.filter { $0.category == "吃饭" }.count == 2)
        #expect(txs.allSatisfy { $0.category != "餐饮" })
        // ③ 规则
        #expect(m.allRules().first { $0.merchantKeyword == "Pret" }?.category == "吃饭")
        // ④ 模板
        #expect(m.allTemplates().first { $0.merchant == "Netflix" }?.categoryName == "吃饭")

        try assertCoherent(m, "改名后账本必须自洽")
    }

    /// 不变量①：改名只碰 `category` 这一列，账的内容一个 bit 都不许动。
    @Test("不变量①：改名前后行数与每一笔的金额/币种/商户/日期逐字节不变")
    func renameLeavesTransactionContentByteIdentical() throws {
        let m = try makeManager()
        try seedLedger(m)
        let before = try ledgerSignature(m)

        try m.renameCategory(from: "日用", to: "Groceries")
        let after = try ledgerSignature(m)

        #expect(before.count == 6)
        #expect(before == after)
        try assertCoherent(m, "改名后不许留孤儿规则")
    }

    @Test("预览与落库是同一份判据：plan 的三个数就是真的被改掉的三个数")
    func previewMatchesCommitExactly() throws {
        let m = try makeManager()
        try seedLedger(m)

        let preview = m.categoryRenamePlan(from: "交通", to: "Transport")
        let committed = try m.renameCategory(from: "交通", to: "Transport")
        #expect(preview == committed)
        // 再核一遍：真的就是那么多行变了。
        let txs = try m.context.fetch(FetchDescriptor<Transaction>())
        #expect(txs.filter { $0.category == "Transport" }.count == committed.transactionCount)
    }

    /// 只改大小写必须**真的改掉**。这是最容易被 `canonicalCategoryName` 静默吃掉的一档：
    /// 折叠索引若不排除源分类自己，`Food → food` 会被折回 `Food`，用户按了保存却什么都没发生。
    @Test("只改大小写也算改名（折叠索引必须排除源分类自己）")
    func caseOnlyRenameActuallyLands() throws {
        let m = try makeManager()
        _ = try m.createCategory(named: "Food")
        try m.saveTransaction(amount: 5, currency: "GBP", merchant: "Pret", category: "Food")

        let plan = try m.renameCategory(from: "Food", to: "food")
        #expect(plan.isMerge == false)
        #expect(plan.landingName == "food")
        #expect(m.getAllCategoryNames() == ["food"])
        let txs = try m.context.fetch(FetchDescriptor<Transaction>())
        #expect(txs.map(\.category) == ["food"])
    }

    /// 不变量④：同名改名**一个字节都不写**。
    @Test("不变量④：同名改名零副作用（幂等）")
    func sameNameRenameIsANoOp() throws {
        let m = try makeManager()
        try seedLedger(m)
        let before = try ledgerSignature(m)
        let namesBefore = m.getAllCategoryNames()

        let plan = try m.renameCategory(from: "餐饮", to: "餐饮")
        #expect(plan.changesNothing)
        #expect(plan.transactionCount == 0)
        #expect(plan.ruleCount == 0)
        #expect(plan.templateCount == 0)
        #expect(try ledgerSignature(m) == before)
        #expect(m.getAllCategoryNames() == namesBefore)

        // 前后空白也算同一个名字（折叠键 trim 过）——同样零副作用。
        #expect(try m.renameCategory(from: "餐饮", to: "  餐饮  ").changesNothing)
        #expect(m.getAllCategoryNames() == namesBefore)
    }

    /// 幂等的第二种问法：`f(f(x)) == f(x)`。
    @Test("改名两次：第二次一个字节都不写")
    func renameTwiceIsIdempotent() throws {
        let m = try makeManager()
        try seedLedger(m)
        try m.renameCategory(from: "餐饮", to: "吃饭")
        let after = try ledgerSignature(m)
        let names = m.getAllCategoryNames()

        let second = try m.renameCategory(from: "吃饭", to: "吃饭")
        #expect(second.changesNothing)
        #expect(try ledgerSignature(m) == after)
        #expect(m.getAllCategoryNames() == names)
    }

    @Test("⛔ 哨兵 Uncategorized 既不能当改名的源，也不能当目标")
    func sentinelIsNeitherSourceNorTarget() throws {
        let m = try makeManager()
        try seedLedger(m)
        // 源：库里根本没有这一行，判据也直接拒。
        #expect(m.categoryRenamePlan(from: "Uncategorized", to: "杂项") == nil)
        #expect(m.categoryRenamePlan(from: "uncategorized", to: "杂项") == nil)
        // 目标：把一个真分类改名成哨兵 = 让它在每一屏都显示成「未分类」。
        #expect(m.categoryRenamePlan(from: "餐饮", to: "Uncategorized") == nil)
        #expect(m.categoryRenamePlan(from: "餐饮", to: " UNCATEGORIZED ") == nil)
        #expect(m.categoryRenamePlan(from: "餐饮", to: "   ") == nil)
        // 源分类不存在时同样返回 nil，⛔ 不许「顺手建一个」。
        #expect(m.categoryRenamePlan(from: "并不存在", to: "杂项") == nil)
        #expect(m.getAllCategoryNames().count == 3)
    }

    @Test("大小写变体的历史账也跟着归一（词表是 Food，账上是 food）")
    func caseVariantRowsAreSweptTogether() throws {
        let m = try makeManager()
        _ = try m.createCategory(named: "Food")
        // 直接构造一行大小写不同的历史账（导入/更早版本留下的可达状态）。
        let stray = Transaction(amount: 3, currencyCode: "GBP", merchant: "Old",
                                date: Date(), category: "food")
        m.context.insert(stray)
        try m.context.save()

        let plan = try m.renameCategory(from: "Food", to: "Dining")
        #expect(plan.transactionCount == 1)
        let txs = try m.context.fetch(FetchDescriptor<Transaction>())
        #expect(txs.map(\.category) == ["Dining"])
    }
}

// MARK: - 合并

@MainActor
struct CategoryMergeTests {

    @Test("改成已经存在的名字 = 合并：源分类消失，账与规则并过去")
    func renameIntoExistingNameMerges() throws {
        let m = try makeManager()
        try seedLedger(m)

        let plan = try m.renameCategory(from: "日用", to: "餐饮")
        #expect(plan.isMerge)
        #expect(plan.sourceName == "日用")
        #expect(plan.landingName == "餐饮")
        #expect(plan.transactionCount == 2)
        #expect(plan.ruleCount == 1)
        #expect(plan.templateCount == 1)

        let names = m.getAllCategoryNames()
        #expect(!names.contains("日用"))
        #expect(names.contains("餐饮"))
        #expect(names.count == 2)

        let txs = try m.context.fetch(FetchDescriptor<Transaction>())
        #expect(txs.filter { $0.category == "餐饮" }.count == 4)
        #expect(txs.count == 6)
        try assertCoherent(m, "合并后账本必须自洽")
    }

    @Test("合并的目标名走大小写折叠：输入 dining 命中已有的 Dining，落地用已有拼写")
    func mergeTargetFoldsToExistingSpelling() throws {
        let m = try makeManager()
        _ = try m.createCategory(named: "Dining")
        _ = try m.createCategory(named: "Snacks")
        try m.saveTransaction(amount: 4, currency: "GBP", merchant: "Greggs", category: "Snacks")

        let plan = try m.renameCategory(from: "Snacks", to: "dining")
        #expect(plan.isMerge)
        #expect(plan.landingName == "Dining")     // ⛔ 不是用户敲的 "dining"
        #expect(m.getAllCategoryNames() == ["Dining"])
        let txs = try m.context.fetch(FetchDescriptor<Transaction>())
        #expect(txs.map(\.category) == ["Dining"])
    }

    /// 不变量②：随机账本 + 随机合并序列。
    ///
    /// ⚠️ 语料形状是这条测试的全部价值（轮 17 的教训：「压测语料形状不对，等于没压」）：
    /// 每个分类都必须**同时**长出账、规则和模板，否则「漏改规则」「漏改模板」这两种
    /// 坏法在随机序列里根本没有机会现形。
    @Test("不变量②：合并 fuzz —— 每笔账恰好属于一个分类，规则表无重复键，账的内容不变",
          arguments: [11, 22, 33, 44, 55, 66, 77, 88])
    func mergeFuzzKeepsLedgerCoherent(seed: Int) throws {
        var rng = SplitMix64(state: UInt64(seed) &* 0x9E37_79B9_7F4A_7C15 &+ 1)
        let m = try makeManager()

        // 6 个分类，每个都带上账 + 规则 + 模板。
        let categories = (0..<6).map { "C\($0)" }
        for (i, c) in categories.enumerated() {
            _ = try m.createCategory(named: c)
            for j in 0..<3 {
                try m.saveTransaction(
                    amount: Double((i + 1) * 10 + j) / 4.0,
                    currency: j % 2 == 0 ? "GBP" : "EUR",
                    merchant: "Shop\(i)x\(j)",
                    date: Date(timeIntervalSince1970: Double(1_700_000_000 + i * 86_400 + j)),
                    category: c)
            }
            try m.upsertRule(merchant: "Rule\(i)", category: c)
            try m.addTemplate(merchant: "Tpl\(i)", amount: Double(i + 1), currency: "GBP",
                              categoryName: c, period: RecurringTemplate.periodMonthly,
                              nextDueDate: Date())
        }

        let signatureBefore = try ledgerSignature(m)
        let txCountBefore = try m.context.fetch(FetchDescriptor<Transaction>()).count
        var alive = categories

        // 随机做 5 次合并（每次把一个分类并进另一个）。
        for _ in 0..<5 where alive.count >= 2 {
            let from = Int(rng.next() % UInt64(alive.count))
            var to = Int(rng.next() % UInt64(alive.count))
            if to == from { to = (to + 1) % alive.count }
            let source = alive[from]
            let target = alive[to]

            let plan = try m.renameCategory(from: source, to: target)
            #expect(plan.isMerge)
            #expect(plan.landingName == target)
            alive.remove(at: from)

            // 每一步都自洽：账的内容没动、每笔账属于一个真分类、规则表无重复键。
            #expect(try ledgerSignature(m) == signatureBefore)
            #expect(try m.context.fetch(FetchDescriptor<Transaction>()).count == txCountBefore)
            #expect(Set(m.getAllCategoryNames()) == Set(alive))
            try assertCoherent(m, "fuzz 第 \(6 - alive.count) 次合并之后")
            // 词表每次恰好少一个 —— 「合并」的定义就是两个变一个。
            #expect(m.getAllCategoryNames().count == alive.count)
        }

        // 收官：全部账仍然是 18 笔、内容逐字节不变、每一笔都归在活着的分类里。
        #expect(try ledgerSignature(m) == signatureBefore)
        let finalKeys = Set(m.getAllCategoryNames())
        for t in try m.context.fetch(FetchDescriptor<Transaction>()) {
            #expect(finalKeys.contains(t.category))
        }
    }
}

// MARK: - 不变量③ 删除

@MainActor
struct CategoryDeleteTests {

    @Test("删除：账变成哨兵、规则一起删、模板清掉预设分类、分类行消失")
    func deleteMovesTransactionsToSentinelAndDropsRules() throws {
        let m = try makeManager()
        try seedLedger(m)

        let plan = try m.deleteCategory("日用")
        #expect(plan.name == "日用")
        #expect(plan.transactionCount == 2)
        #expect(plan.ruleCount == 1)
        #expect(plan.templateCount == 1)

        #expect(!m.getAllCategoryNames().contains("日用"))
        #expect(m.getAllCategoryNames().count == 2)

        let txs = try m.context.fetch(FetchDescriptor<Transaction>())
        #expect(txs.count == 6)                                     // ⛔ 一笔账都不许丢
        #expect(txs.filter { $0.category == "Uncategorized" }.count == 2)
        #expect(m.allRules().map(\.merchantKeyword).sorted() == ["Pret", "TfL"])
        #expect(m.allTemplates().first { $0.merchant == "Rent" }?.categoryName == nil)
        try assertCoherent(m, "删除后账本必须自洽")
    }

    /// 不变量③：删除之后**全表扫描**，四张表里不许再有任何裸字符串指向旧名。
    @Test("不变量③：删除后全表扫描，没有任何裸字符串还指向旧名")
    func deleteLeavesNoBareStringBehind() throws {
        let m = try makeManager()
        try seedLedger(m)
        // 再加一条大小写变体的历史账，确保扫描判据是**折叠键**而不是精确相等。
        let stray = Transaction(amount: 1, currencyCode: "GBP", merchant: "Old",
                                date: Date(), category: "日用 ")
        m.context.insert(stray)
        try m.context.save()

        try m.deleteCategory("日用")

        let doomed = TransactionManager.categoryFoldKey("日用")
        for t in try m.context.fetch(FetchDescriptor<Transaction>()) {
            #expect(TransactionManager.categoryFoldKey(t.category) != doomed)
        }
        for r in m.allRules() {
            #expect(TransactionManager.categoryFoldKey(r.category) != doomed)
        }
        for t in m.allTemplates() {
            #expect(TransactionManager.categoryFoldKey(t.categoryName ?? "") != doomed)
        }
        for c in try m.context.fetch(FetchDescriptor<TransactionCategory>()) {
            #expect(TransactionManager.categoryFoldKey(c.name) != doomed)
        }
    }

    @Test("删除的预览与落库是同一份判据")
    func deletePreviewMatchesCommit() throws {
        let m = try makeManager()
        try seedLedger(m)
        let preview = m.categoryDeletePlan("交通")
        let committed = try m.deleteCategory("交通")
        #expect(preview == committed)
    }

    @Test("⛔ 哨兵不可删除；不存在的分类也不假装删掉了什么")
    func sentinelAndMissingCategoriesCannotBeDeleted() throws {
        let m = try makeManager()
        try seedLedger(m)
        #expect(m.categoryDeletePlan("Uncategorized") == nil)
        #expect(m.categoryDeletePlan("uncategorized") == nil)
        #expect(m.categoryDeletePlan("并不存在") == nil)
        #expect(m.categoryDeletePlan("  ") == nil)
        #expect(m.getAllCategoryNames().count == 3)
    }

    @Test("删掉一个没人用的分类：说「还没有用到」，也真的什么都没波及")
    func deletingAnUnusedCategoryTouchesNothingElse() throws {
        let m = try makeManager()
        try seedLedger(m)
        _ = try m.createCategory(named: "闲置")
        let before = try ledgerSignature(m)

        let plan = try m.deleteCategory("闲置")
        #expect(plan.transactionCount == 0)
        #expect(plan.ruleCount == 0)
        #expect(plan.templateCount == 0)
        #expect(try ledgerSignature(m) == before)
        #expect(m.allRules().count == 3)
    }
}

// MARK: - 新建

@MainActor
struct CategoryCreateTests {

    @Test("新建一个分类")
    func createAddsOneRow() throws {
        let m = try makeManager()
        #expect(try m.createCategory(named: "  医疗  ") == "医疗")
        #expect(m.getAllCategoryNames() == ["医疗"])
    }

    @Test("撞上已有分类（含大小写折叠）时返回 nil 且一个字节不写")
    func createIsANoOpWhenTheNameAlreadyExists() throws {
        let m = try makeManager()
        _ = try m.createCategory(named: "Food")
        #expect(try m.createCategory(named: "food") == nil)
        #expect(try m.createCategory(named: " FOOD ") == nil)
        #expect(m.getAllCategoryNames() == ["Food"])
    }

    @Test("⛔ 空名与哨兵都建不出来")
    func createRejectsEmptyAndSentinel() throws {
        let m = try makeManager()
        #expect(throws: LedgerIntentError.self) { try m.createCategory(named: "   ") }
        #expect(throws: LedgerIntentError.self) { try m.createCategory(named: "Uncategorized") }
        #expect(m.getAllCategoryNames().isEmpty)
    }

    @Test("existingCategoryName 返回**库里的拼写** —— 表单的保存闸门与合并提示共用它")
    func existingCategoryNameReturnsStoredSpelling() throws {
        let m = try makeManager()
        _ = try m.createCategory(named: "Dining")
        #expect(m.existingCategoryName(matching: "dining") == "Dining")
        #expect(m.existingCategoryName(matching: " DINING ") == "Dining")
        #expect(m.existingCategoryName(matching: "Snacks") == nil)
        #expect(m.existingCategoryName(matching: "  ") == nil)
    }
}

// MARK: - AI 词表确实跟着改名走（不是「相信它会」，是量出来）

@MainActor
struct CategoryVocabularyFollowsRenameTests {

    /// AI 的分类被 `DynamicGenerationSchema` 的 `anyOf:` 约束在 `getAllCategoryNames()` 上，
    /// 而那是每次分析**现查**数据库。这条只是把「确实跟随」量出来 ——
    /// ⛔ 别把它读成「测了 AI」：它测的是词表这一端。
    @Test("改名后 AI 词表立刻是新名字；删除后旧名从词表里消失")
    func aiVocabularyFollowsRenameAndDelete() throws {
        let m = try makeManager()
        try seedLedger(m)
        #expect(Set(m.getAllCategoryNames()) == ["餐饮", "日用", "交通"])

        try m.renameCategory(from: "餐饮", to: "Dining")
        #expect(Set(m.getAllCategoryNames()) == ["Dining", "日用", "交通"])

        try m.deleteCategory("交通")
        #expect(Set(m.getAllCategoryNames()) == ["Dining", "日用"])
    }
}

// MARK: - 弹窗文案（纯函数，四语都跑得到）

@MainActor
struct CategoryConsequenceCopyTests {

}
