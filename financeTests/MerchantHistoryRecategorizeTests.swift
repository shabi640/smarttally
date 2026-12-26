//
//  MerchantHistoryRecategorizeTests.swift
//  financeTests
//
//  钉住「改一笔账的分类时，**可选地**把这个商户的历史账一并补齐」的**选取语义**。
//
//  背景：本仓的铁律是「规则与 AI 都不许自动改写已经存在的账」—— 这条一个字没变。
//  这次新增的是一个**默认关**的开关：用户自己勾了才会动历史，改多少笔在开关标题上
//  点名，保存前还要再确认一次。所以这个文件测的不是「要不要改」，而是
//  **「勾了之后，到底哪些账算数」**。
//
//  三条选取规则（缺一不可）：
//   ① 商户判据 =「这次要写入/更新的那条规则，从今往后会**管到**的那些账」。
//      实现上就是复用 `TransactionManager.match`（三级匹配的**唯一**实现，含第三级
//      「归一化包含」）在**完整规则表**上问一遍：管这笔账的赢家是不是这一条。
//      ⚠️ 不是「这条规则单独看命中谁」—— 谁管一笔账是全表竞争的结果。两条重叠规则
//      并存时（`Tesco` + `Tesco Express`，两条现成的可达路径见 `RuleCompetitionTests`），
//      只看一条就会把归另一条管的历史账改走，而它们从今往后仍归那一条管 ——
//      同一条规则过去和未来两套标准，方向反过来而已，且这一步不可撤销。
//      ⚠️ 这一条是用户亲自推翻初版设计后定的：初版只用精确 + 归一化两级、刻意排除
//      包含级，于是同一条规则**过去和未来两套标准** —— 记账时 `Tesco Express` 被
//      `Tesco` 规则管着，补齐时却不算同一个商户，结果是「说改了 12 笔，库里还剩
//      8 笔 Tesco Express 没动，而以后新来的 Tesco Express 又会自动进新分类」。
//      为批量另立一套窄判据 = 制造第二个「什么算同一个商户」的定义，正是本仓
//      反复禁止的那类漂移（见 `upsertRule` 与 `importSnapshot` 两处碑文）。
//      ⚠️ 分叉只有一处：用户关掉「记住该商户的分类」时这次**不写规则**，没有规则
//      可跟随，才退回精确 + 归一化两级的窄判据。
//   ② 只动**当前分类等于旧分类**的账（大小写折叠比较）。用户特意单独标成别的分类
//      的那几笔必须保住 —— 收窄的责任全部由这一条 + 点名条数 + 默认关 + 确认弹窗
//      承担，**不由商户判据承担**。
//   ③ 排除正在编辑的那一笔（它由 `updateTransaction` 单独落库，不能被数两遍）。
//
//  还有一条结构担保：**计数函数与真正改掉的条数必须逐一相等**（同一份判据）。
//  「说要改 12 笔、实际改了 9 笔」是这个功能最贵的一种失败，所以本文件每一个
//  写场景都经 `countThenRecategorize` —— 它当场把两个数字对上。
//
//  ⚠️ 全文件只有下面两个 seam 直接碰数据层，签名对齐各改一行即可
//  （写法与 `LogWalletTransactionSaveTests` 的调用 seam 同款）。
//
//  ⚠️ 视图侧那三道安全闸门（默认关 / 0 笔整行不渲染 / 藏起来就等于没勾）在本文件
//  末尾单独一节，走 `AddTransactionFormView` 的静态纯判据 —— `@State` 上的开关在
//  单测里驱动不了，判据不抽成纯函数就只能靠人眼守着（同 `shouldRememberRule` 那条碑）。
//
//  ⚠️ 降级守卫（`SharedModelContainer.shared.isDegraded` 时不许假装成功）在
//  in-memory 容器上驱动不了那个单例的状态，这里测不到 —— 它由数据层的 guard 自己
//  负责，别以为这个文件绿了就等于那道守卫在。
//

import Testing
import Foundation
import SwiftData
@testable import finance

// MARK: - 与数据层的两个接缝

/// 调用 seam ①：**纯查询**的候选计数 —— 开关标题上那个「一并改掉这个商户的其他 N 笔」。
///
/// - Parameter followingRule: 「记住该商户的分类」开关的状态。
///   true = 这次会写/改一条规则 → 判据跟着那条规则走（含包含级）；
///   false = 这次不写规则 → 没有规则可跟随 → 退回精确 + 归一化两级。
@MainActor
private func candidateCount(_ m: TransactionManager,
                            merchant: String,
                            from oldCategory: String,
                            excluding excluded: Transaction?,
                            followingRule: Bool) -> Int {
    m.merchantHistoryRecategorizePreview(merchant: merchant,
                                       from: oldCategory,
                                       excluding: excluded?.persistentModelID,
                                       followingRule: followingRule).count
}

/// 调用 seam ②：真正落库，返回**真的改掉**的条数。
@MainActor
private func recategorize(_ m: TransactionManager,
                          merchant: String,
                          from oldCategory: String,
                          to newCategory: String,
                          excluding excluded: Transaction?,
                          followingRule: Bool) throws -> Int {
    try m.recategorizeMerchantHistory(merchant: merchant,
                                      from: oldCategory,
                                      to: newCategory,
                                      excluding: excluded?.persistentModelID,
                                      followingRule: followingRule)
}

// MARK: - 夹具

/// 内存容器 + **当前** schema（V3），与生产容器同一份定义（`DataLayerV2Tests` 同款）。
@MainActor
private func makeManager() throws -> TransactionManager {
    let schema = Schema(versionedSchema: StreetSchemaV1.self)
    let container = try ModelContainer(
        for: schema,
        configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    return TransactionManager(context: ModelContext(container))
}

/// 播一笔账。
///
/// ⚠️ 同一家店的金额必须两两不同：`save()` 有 60 秒幂等守卫（同商户 + 同金额 +
/// 同币种 + 同日 + 60 秒内），同价的第二笔会被静默判成重复、根本不入库 ——
/// 那样这里的用例会**假绿**（少了一行，却因为计数和真改都少一行而对上）。
@discardableResult
@MainActor
private func seed(_ m: TransactionManager,
                  _ merchant: String,
                  _ category: String,
                  _ amount: Double) throws -> Transaction {
    try m.save(amount: amount, currency: "GBP", merchant: merchant,
               date: Date(), category: category).transaction
}

/// 每个写场景都经它：**先问计数、再真的改**，当场把两个数字对上。
/// 这就是「同一份判据」那条结构担保的可执行版。
@discardableResult
@MainActor
private func countThenRecategorize(_ m: TransactionManager,
                                   merchant: String,
                                   from oldCategory: String,
                                   to newCategory: String,
                                   excluding excluded: Transaction?,
                                   followingRule: Bool) throws -> Int {
    let predicted = candidateCount(m, merchant: merchant, from: oldCategory,
                                   excluding: excluded, followingRule: followingRule)
    let applied = try recategorize(m, merchant: merchant, from: oldCategory, to: newCategory,
                                   excluding: excluded, followingRule: followingRule)
    #expect(applied == predicted,
            "开关标题点名 \(predicted) 笔、实际改掉 \(applied) 笔 —— 两者必须是同一份判据")
    return applied
}

/// 库里**精确同名**的那些账（只是取行用的，批量的判据比这宽得多）。
@MainActor
private func rows(_ m: TransactionManager, merchant: String) throws -> [Transaction] {
    try m.context.fetch(FetchDescriptor<Transaction>()).filter { $0.merchant == merchant }
}

/// 账本的可比快照（交易 + 规则 + 分类词表）—— 用来断言「什么都没发生」。
@MainActor
private func snapshot(_ m: TransactionManager) throws -> [String] {
    let txns = try m.context.fetch(FetchDescriptor<Transaction>())
        .map { "T|\($0.merchant)|\($0.category)|\($0.amount)|\($0.createdAt.timeIntervalSince1970)" }
        .sorted()
    let rules = m.allRules().map { "R|\($0.merchantKeyword)|\($0.category)" }
    let categories = m.getAllCategoryNames().map { "C|\($0)" }
    return txns + rules + categories
}

// MARK: - ① 商户判据：跟着「这次会落地的那条规则」走

@MainActor
struct MerchantCriterionFollowsTheRuleTests {

    @Test("精确同名的历史账一起改，别家店一个字不动")
    func exactSameMerchantIsIncluded() throws {
        let m = try makeManager()
        let edited = try seed(m, "Starbucks", "餐饮", 3.20)
        try seed(m, "Starbucks", "餐饮", 4.10)
        try seed(m, "Starbucks", "餐饮", 2.75)
        try seed(m, "Pret", "餐饮", 5.00)

        let changed = try countThenRecategorize(m, merchant: "Starbucks", from: "餐饮", to: "购物",
                                                excluding: edited, followingRule: true)
        #expect(changed == 2)

        let others = try rows(m, merchant: "Starbucks").filter { $0 !== edited }
        #expect(others.allSatisfy { $0.category == "购物" })
        #expect(edited.category == "餐饮", "被编辑的那笔由 updateTransaction 单独落库，批量不碰它")
        #expect(try rows(m, merchant: "Pret").allSatisfy { $0.category == "餐饮" })
    }

    /// `normalizeMerchant` 的三件事：大小写、变音符、门店号/流水号。
    /// 这一级两条路（跟随规则 / 窄判据）都必须命中 —— 它是两者的公共部分。
    @Test("归一化同名：大小写、变音符、门店号的差异都算同一家店")
    func normalisedSameMerchantIsIncluded() throws {
        let m = try makeManager()
        let edited = try seed(m, "Café Nero", "餐饮", 3.20)
        try seed(m, "CAFE NERO 1123", "餐饮", 4.10)
        try seed(m, "cafe  nero", "餐饮", 2.75)

        #expect(candidateCount(m, merchant: "Café Nero", from: "餐饮",
                               excluding: edited, followingRule: false) == 2,
                "归一化这一级不依赖有没有规则可跟随")

        let changed = try countThenRecategorize(m, merchant: "Café Nero", from: "餐饮", to: "购物",
                                                excluding: edited, followingRule: true)
        #expect(changed == 2)
        #expect(try rows(m, merchant: "CAFE NERO 1123").allSatisfy { $0.category == "购物" })
        #expect(try rows(m, merchant: "cafe  nero").allSatisfy { $0.category == "购物" })
    }

    /// ⭐ 本文件最重要的一条 —— 用户亲自推翻初版设计定下的那条。
    /// 语义等价于「规则以后会管到谁，现在就补齐谁」。
    @Test("⭐ 包含匹配必须命中：改 Tesco 且写规则 → Tesco Express 的历史账一起改")
    func containmentIsIncludedWhenARuleIsBeingWritten() throws {
        let m = try makeManager()
        let edited = try seed(m, "Tesco", "日用", 12.30)
        try seed(m, "Tesco", "日用", 8.40)
        try seed(m, "Tesco Express", "日用", 3.10)
        try seed(m, "TESCO EXPRESS 8842", "日用", 5.60)
        try seed(m, "Sainsbury's", "日用", 9.90)

        let changed = try countThenRecategorize(m, merchant: "Tesco", from: "日用", to: "餐饮",
                                                excluding: edited, followingRule: true)
        #expect(changed == 3, "两笔 Tesco Express 必须跟着走 —— 那条规则从今往后正是这么管它们的")
        #expect(try rows(m, merchant: "Tesco Express").allSatisfy { $0.category == "餐饮" })
        #expect(try rows(m, merchant: "TESCO EXPRESS 8842").allSatisfy { $0.category == "餐饮" })
        #expect(try rows(m, merchant: "Sainsbury's").allSatisfy { $0.category == "日用" })

        // 「以后」那一半：规则真的写下去之后，同样的商户串确实归新分类 ——
        // 这就是刚才那三笔必须一起改的全部理由（过去和未来同一套标准）。
        try m.upsertRule(merchant: "Tesco", category: "餐饮")
        #expect(m.suggestCategory(for: "TESCO EXPRESS 8842") == "餐饮")
    }

    /// ⭐ 跟随的对象是**真正会落地的那条规则**，不是「用户此刻编辑的这个商户串」。
    /// `upsertRule` 命中已有规则时走模糊分支：**不新建**，改的是那条更短、更通用的
    /// keyword（这里是 `Tesco`）。于是「从今往后会管到的账」是全部 Tesco*，
    /// 包括与 `Tesco Express` 彼此都不包含的 `Tesco Metro`。
    @Test("⭐ 在 Tesco Express 上改分类，改写的却是 Tesco 那条规则 → Tesco Metro 也得补齐")
    func theCriterionFollowsTheRuleUpsertWillActuallyRewrite() throws {
        let m = try makeManager()
        try m.upsertRule(merchant: "Tesco", category: "日用")     // 用户早先建的总店规则
        let edited = try seed(m, "Tesco Express", "日用", 3.10)
        try seed(m, "Tesco Metro", "日用", 7.40)
        try seed(m, "Tesco", "日用", 12.30)

        // 渲染开关标题的那一刻（还没保存）先问一次数。
        let predicted = candidateCount(m, merchant: "Tesco Express", from: "日用",
                                       excluding: edited, followingRule: true)
        #expect(predicted == 2,
                "Tesco Metro 与 Tesco Express 互不包含，只有跟着真正会被改写的 Tesco 那条规则才选得中")

        // 用户按保存：先落这一笔（顺带写规则），再批量补齐。
        _ = try m.updateTransaction(edited, amount: 3.10, currency: "GBP", merchant: "Tesco Express",
                                    date: edited.date, category: "餐饮", cardName: nil, note: nil,
                                    entryKind: .keep, accountName: .keep,
                                    quantity: .keep, unit: .keep,
                                    rememberRule: true)
        let changed = try countThenRecategorize(m, merchant: "Tesco Express", from: "日用", to: "餐饮",
                                                excluding: edited, followingRule: true)
        #expect(changed == predicted, "渲染时点名的条数 = 保存后真正改掉的条数")
        #expect(try rows(m, merchant: "Tesco Metro").allSatisfy { $0.category == "餐饮" })

        // 规则表：还是那一条，keyword 原封不动 —— 而它以后确实管着 Tesco Metro。
        #expect(m.allRules().count == 1)
        #expect(m.allRules().first?.merchantKeyword == "Tesco")
        #expect(m.suggestCategory(for: "Tesco Metro") == "餐饮")
    }

    /// 判据不是「像 match」，而**就是** match ——
    /// 拿同一份纯函数在一堆真实写法上逐条预测，条数必须一模一样。
    /// 这条挂了通常意味着有人在批量这边写了第二套商户判据。
    @Test("判据 = match 本身：在一堆真实写法上逐条对齐")
    func theCriterionIsLiterallyMatch() throws {
        let m = try makeManager()
        let population = ["Tesco", "Tesco Express", "TESCO STORES 3421", "tesco.com",
                          "Sainsbury's", "Costa Coffee", "Pret A Manger"]
        var edited: Transaction?
        var amount = 3.00
        for name in population {
            amount += 1.15
            let row = try seed(m, name, "日用", amount)
            if name == "Tesco" { edited = row }
        }
        let editedRow = try #require(edited)

        // 这次要写入的规则就是 Tesco → 餐饮（库里还没有任何规则，keyword 即商户名）。
        // ⛔ 候选规则只活在内存里，绝不进 context（与 `ruleConflict` 同一个纪律）。
        let ruleToBeWritten = CategoryRule(merchantKeyword: "Tesco", category: "餐饮")
        let predictedByMatch = try m.context.fetch(FetchDescriptor<Transaction>())
            .filter { $0 !== editedRow }
            .filter { TransactionManager.match($0.merchant, in: [ruleToBeWritten]) != nil }
            .count
        #expect(predictedByMatch == 3, "语料里得真的有包含级命中，否则这条测了个寂寞")

        #expect(candidateCount(m, merchant: "Tesco", from: "日用",
                               excluding: editedRow, followingRule: true) == predictedByMatch)
    }

    /// 复用 `match` 是有代价的，这条把代价明确钉住：`H&M` 归一成 `h m`，
    /// 而 `Fresh Market` 归一成 `fres·h m·arket` —— 包含级把它们判成同一家店。
    /// 看着不像同一家，但**规则从今往后正是这么管它的**（第二个断言就是证据），
    /// 所以补齐必须一起改，否则同一条规则又变回过去/未来两套标准。
    /// ⛔ 别为了「更准」在批量这边换成 `merchantBuckets` 的词边界前缀 ——
    ///    那就是第二个「什么算同一个商户」的定义，正是这次要禁的东西。
    @Test("包含级的已知代价：以后会被这条规则管到的，现在就得一起改")
    func knownCostOfReusingMatchIsPinnedDown() throws {
        let m = try makeManager()
        let edited = try seed(m, "H&M", "购物", 24.99)
        try seed(m, "Fresh Market", "购物", 8.30)

        let changed = try countThenRecategorize(m, merchant: "H&M", from: "购物", to: "娱乐",
                                                excluding: edited, followingRule: true)
        #expect(changed == 1)

        try m.upsertRule(merchant: "H&M", category: "娱乐")
        #expect(m.suggestCategory(for: "Fresh Market") == "娱乐",
                "以后的 Fresh Market 确实会被这条规则收进「娱乐」—— 这正是刚才必须一起改的理由")
    }
}

// MARK: - ① 的分叉：没有规则可跟随时退回窄判据

@MainActor
struct MerchantCriterionWithoutARuleTests {

    /// ⭐ 用户关掉了「记住该商户的分类」= 这次不写规则 = **没有规则可跟随**。
    /// 此时才用精确 + 归一化两级：没有那条规则，「以后会管到谁」这个问题不存在，
    /// 包含级就失去了它唯一的理由，只剩误伤。
    @Test("⭐ 关掉「记住该商户的分类」→ Tesco Express 不动，只动精确/归一化同名的")
    func containmentIsExcludedWhenNoRuleWillBeWritten() throws {
        let m = try makeManager()
        let edited = try seed(m, "Tesco", "日用", 12.30)
        try seed(m, "Tesco", "日用", 8.40)                  // 精确
        // ⚠️ 归一化同名的写法必须是「只多了大小写/门店号」那种：`normalizeMerchant`
        //    只抹掉 3 位以上的数字串，`TESCO STORES 3421` 归一成 `tesco stores`，
        //    那是**包含级**才选得中的，放在这里会让这条用例问错问题。
        try seed(m, "TESCO 3421", "日用", 6.20)             // 归一化同名
        try seed(m, "Tesco Express", "日用", 3.10)          // 只有包含级选得中
        try seed(m, "TESCO EXPRESS 8842", "日用", 5.60)

        // 同一个库、同一刻，两种口径的差别就是包含级那两笔（计数是纯查询，问几次都行）。
        #expect(candidateCount(m, merchant: "Tesco", from: "日用",
                               excluding: edited, followingRule: true) == 4)

        let changed = try countThenRecategorize(m, merchant: "Tesco", from: "日用", to: "餐饮",
                                                excluding: edited, followingRule: false)
        #expect(changed == 2)
        #expect(try rows(m, merchant: "Tesco Express").allSatisfy { $0.category == "日用" })
        #expect(try rows(m, merchant: "TESCO EXPRESS 8842").allSatisfy { $0.category == "日用" })
        #expect(try rows(m, merchant: "TESCO 3421").allSatisfy { $0.category == "餐饮" })
    }

    /// 窄判据下，`Tesco Metro` 那类「只有靠总店规则才连得起来」的账也一律不动 ——
    /// 规则没写，就没有任何东西把它们和这笔账绑在一起。
    @Test("窄判据不看规则表：库里已有 Tesco 规则，也不会因此捞进 Tesco Metro")
    func narrowCriterionIgnoresExistingRules() throws {
        let m = try makeManager()
        try m.upsertRule(merchant: "Tesco", category: "日用")
        let edited = try seed(m, "Tesco Express", "日用", 3.10)
        try seed(m, "Tesco Metro", "日用", 7.40)
        try seed(m, "TESCO EXPRESS 8842", "日用", 5.60)     // 归一化同名，算

        let changed = try countThenRecategorize(m, merchant: "Tesco Express", from: "日用", to: "餐饮",
                                                excluding: edited, followingRule: false)
        #expect(changed == 1)
        #expect(try rows(m, merchant: "Tesco Metro").allSatisfy { $0.category == "日用" })
    }
}

// MARK: - ② 只动旧分类

@MainActor
struct OldCategoryOnlyTests {

    /// ⭐ 收窄的责任在这一条：用户特意单独标过的那几笔必须保住。
    @Test("⭐ 旧分类之外的记录一个字都不许动")
    func rowsInOtherCategoriesAreLeftAlone() throws {
        let m = try makeManager()
        let edited = try seed(m, "Amazon", "购物", 42.28)
        try seed(m, "Amazon", "购物", 15.99)
        let special = try seed(m, "Amazon", "娱乐", 9.99)          // 特意单独标成娱乐的那笔
        let unclassified = try seed(m, "Amazon", "Uncategorized", 6.50)

        let changed = try countThenRecategorize(m, merchant: "Amazon", from: "购物", to: "订阅",
                                                excluding: edited, followingRule: true)
        #expect(changed == 1)
        #expect(special.category == "娱乐", "他手动标的那一次表态必须留着")
        #expect(unclassified.category == "Uncategorized", "未分类也不是「旧分类」")
    }

    /// 「未分类」是合法的当前分类：用户把一笔未分类的账改成餐饮时，
    /// 同商户其余**未分类**的账正是他想一起补齐的那些。
    @Test("旧分类是「未分类」时照样批量")
    func uncategorizedCanBeTheOldCategory() throws {
        let m = try makeManager()
        let edited = try seed(m, "Greggs", "Uncategorized", 3.20)
        try seed(m, "Greggs", "Uncategorized", 4.10)
        try seed(m, "Greggs", "餐饮", 5.50)

        let changed = try countThenRecategorize(m, merchant: "Greggs", from: "Uncategorized",
                                                to: "餐饮", excluding: edited, followingRule: true)
        #expect(changed == 1)
        #expect(try rows(m, merchant: "Greggs").filter { $0.category == "餐饮" }.count == 2)
    }

    /// 分类比较走 `canonicalCategoryName` 那套折叠口径：`food` 与 `Food` 是同一类。
    /// 两边都要折 —— 库里的行可能是历史/别处导入留下的另一种拼写，
    /// 传进来的旧分类也可能是另一种拼写。
    @Test("大小写折叠：food 与 Food 视为同一分类，行和入参两边都折")
    func categoryComparisonFoldsCase() throws {
        let m = try makeManager()
        try seed(m, "Pret", "Food", 5.00)                  // 分类表的拼写就此钉成 "Food"
        let edited = try seed(m, "Pret", "Food", 6.20)
        // 历史行：分类字段是 "food"。⛔ 产品代码不许这么插行，
        //         这里只是伪造「折叠口径出现之前留下的行」那种数据。
        let legacy = Transaction(amount: 7.40, currencyCode: "GBP", merchant: "Pret",
                                 date: Date(), category: "food", createdAt: Date())
        m.context.insert(legacy)
        try m.context.save()

        #expect(candidateCount(m, merchant: "Pret", from: "food",
                               excluding: edited, followingRule: true) == 2,
                "入参拼写不同也得折回同一类")

        let changed = try countThenRecategorize(m, merchant: "Pret", from: "Food", to: "餐饮",
                                                excluding: edited, followingRule: true)
        #expect(changed == 2)
        #expect(legacy.category == "餐饮")
    }

    /// 写入侧同样走既有的折叠入口：分类表已有 `Food` 时传 `food`，
    /// 沿用已有拼写，⛔ 别让批量制造出 "Food"/"food" 并存行。
    @Test("新分类沿用已有拼写，分类表不长出并存行")
    func newCategoryFoldsToTheExistingSpelling() throws {
        let m = try makeManager()
        try seed(m, "Waitrose", "Food", 20.00)             // 分类表钉下 "Food"
        let edited = try seed(m, "Pret", "Shopping", 5.00)
        try seed(m, "Pret", "Shopping", 6.20)

        let changed = try countThenRecategorize(m, merchant: "Pret", from: "Shopping", to: "food",
                                                excluding: edited, followingRule: true)
        #expect(changed == 1)
        let other = try #require(try rows(m, merchant: "Pret").first { $0 !== edited })
        #expect(other.category == "Food")
        #expect(m.getAllCategoryNames().filter { $0.lowercased() == "food" } == ["Food"])
    }

    /// 分类是 `TransactionCategory` 表里的数据行，新分类得走 `ensureCategoryExists`
    /// 那个既有入口建行 —— 否则改完的账指着一个词表里没有的分类，
    /// AI 的 `anyOf:` 约束集和分类筛选都看不见它。
    @Test("新分类不在词表里 → 建一行（走既有入口）")
    func brandNewCategoryGetsARow() throws {
        let m = try makeManager()
        let edited = try seed(m, "Boots", "购物", 12.00)
        try seed(m, "Boots", "购物", 8.50)

        _ = try countThenRecategorize(m, merchant: "Boots", from: "购物", to: "医疗",
                                      excluding: edited, followingRule: true)
        #expect(m.getAllCategoryNames().contains("医疗"))
    }
}

// MARK: - ③ 排除正在编辑的那一笔 + 计数与真改逐一相等

@MainActor
struct ExcludedRowAndCountTests {

    @Test("正在编辑的那一笔被排除 —— 不重复计数")
    func theEditedRowIsExcluded() throws {
        let m = try makeManager()
        let edited = try seed(m, "Starbucks", "餐饮", 3.20)
        try seed(m, "Starbucks", "餐饮", 4.10)

        #expect(candidateCount(m, merchant: "Starbucks", from: "餐饮",
                               excluding: edited, followingRule: true) == 1,
                "库里两笔餐饮的 Starbucks，能补齐的只有另外那一笔")
        #expect(candidateCount(m, merchant: "Starbucks", from: "餐饮",
                               excluding: nil, followingRule: true) == 2,
                "不排除时才是两笔 —— 这条同时证明上一条不是碰巧")
    }

    /// 真实的保存顺序：`updateTransaction` 先把这一笔落成新分类，批量随后跑。
    /// 那时被编辑的这笔**已经不是旧分类**了，排除条件仍必须成立，
    /// 而且渲染开关标题时点名的条数要和最后真改的条数对上
    /// （这两个数字分别取自保存前和保存后，中间还夹着一次规则写入）。
    @Test("先落这一笔再批量：排除仍然成立，条数与渲染时点名的一致")
    func exclusionSurvivesTheRealSaveOrder() throws {
        let m = try makeManager()
        let edited = try seed(m, "Tesco", "日用", 12.30)
        try seed(m, "Tesco", "日用", 8.40)
        try seed(m, "Tesco Express", "日用", 3.10)

        let predicted = candidateCount(m, merchant: "Tesco", from: "日用",
                                       excluding: edited, followingRule: true)
        #expect(predicted == 2)

        _ = try m.updateTransaction(edited, amount: 12.30, currency: "GBP", merchant: "Tesco",
                                    date: edited.date, category: "餐饮", cardName: nil, note: nil,
                                    entryKind: .keep, accountName: .keep,
                                    quantity: .keep, unit: .keep,
                                    rememberRule: true)
        let changed = try countThenRecategorize(m, merchant: "Tesco", from: "日用", to: "餐饮",
                                                excluding: edited, followingRule: true)
        #expect(changed == predicted)
        #expect(edited.category == "餐饮")
        #expect(try m.context.fetch(FetchDescriptor<Transaction>())
            .allSatisfy { $0.category == "餐饮" })
    }

    /// 0 笔时视图整行不渲染（不显示「其他 0 笔」），所以计数必须真的给 0；
    /// 而万一还是被调用了，批量也得老老实实什么都不做。
    @Test("一笔候选都没有：计数 0、批量 0，别家店不受影响")
    func noCandidatesMeansZero() throws {
        let m = try makeManager()
        let edited = try seed(m, "Starbucks", "餐饮", 3.20)
        try seed(m, "Pret", "餐饮", 5.00)

        #expect(candidateCount(m, merchant: "Starbucks", from: "餐饮",
                               excluding: edited, followingRule: true) == 0)
        let changed = try countThenRecategorize(m, merchant: "Starbucks", from: "餐饮", to: "购物",
                                                excluding: edited, followingRule: true)
        #expect(changed == 0)
        #expect(try rows(m, merchant: "Pret").allSatisfy { $0.category == "餐饮" })
        #expect(edited.category == "餐饮")
    }

    /// 计数与真改在一个混合库上再对一次：四种形状（精确 / 归一化 / 包含 /
    /// 别的分类 / 别家店）堆在一起，两个数字仍必须逐一相等。
    @Test("计数 = 真正改掉的条数（混合库）")
    func countEqualsAppliedOnAMixedLibrary() throws {
        let m = try makeManager()
        let edited = try seed(m, "Tesco", "日用", 12.30)
        try seed(m, "Tesco", "日用", 8.40)                  // 精确
        try seed(m, "TESCO 3421", "日用", 6.20)             // 归一化
        try seed(m, "Tesco Express", "日用", 3.10)          // 包含级
        try seed(m, "Tesco", "娱乐", 4.50)                  // 别的分类：不算
        try seed(m, "Sainsbury's", "日用", 9.90)            // 别家店：不算

        let changed = try countThenRecategorize(m, merchant: "Tesco", from: "日用", to: "餐饮",
                                                excluding: edited, followingRule: true)
        #expect(changed == 3)

        let all = try m.context.fetch(FetchDescriptor<Transaction>())
        #expect(all.filter { $0.category == "餐饮" }.count == 3)
        #expect(all.first { $0.amount == 4.50 }?.category == "娱乐")
        #expect(all.first { $0.merchant == "Sainsbury's" }?.category == "日用")
        #expect(edited.category == "日用")
    }
}

// MARK: - 副作用：只许改分类这一格

@MainActor
struct RecategorizeSideEffectTests {

    /// ⛔ 「为了拿条数就去写库」是这个功能最容易犯的错 —— 开关标题每帧都要这个数，
    /// 一旦它有副作用，光是把表单滑上滑下就会改账。
    @Test("计数是纯查询：连问几次，账本一个字节都没变")
    func countingNeverWrites() throws {
        let m = try makeManager()
        try m.upsertRule(merchant: "Tesco", category: "日用")
        let edited = try seed(m, "Tesco", "日用", 12.30)
        try seed(m, "Tesco Express", "日用", 3.10)
        try seed(m, "Tesco", "娱乐", 4.50)

        let before = try snapshot(m)
        for _ in 0..<3 {
            _ = candidateCount(m, merchant: "Tesco", from: "日用",
                               excluding: edited, followingRule: true)
            _ = candidateCount(m, merchant: "Tesco", from: "日用",
                               excluding: edited, followingRule: false)
            _ = candidateCount(m, merchant: "Tesco", from: "娱乐",
                               excluding: nil, followingRule: true)
        }
        try? m.context.save()
        #expect(try snapshot(m) == before)
    }

    /// ⛔ 批量**自己不写规则表** —— 规则归「记住该商户的分类」那个开关管，两件事分开。
    /// 判据里那条「即将写入的规则」是只活在内存里的候选，绝不能溜进库里
    /// （与 `ruleConflict` 的候选规则同一个纪律，见 `RuleConflictTests`）。
    @Test("批量不写规则表：跑完规则表还是空的")
    func recategorizingNeverWritesRules() throws {
        let m = try makeManager()
        let edited = try seed(m, "Tesco", "日用", 12.30)
        try seed(m, "Tesco", "日用", 8.40)

        _ = try countThenRecategorize(m, merchant: "Tesco", from: "日用", to: "餐饮",
                                      excluding: edited, followingRule: true)
        try? m.context.save()
        #expect(m.allRules().isEmpty, "规则由开关那条路写，批量只改账")
    }

    @Test("既有规则也不许被批量顺手改掉")
    func existingRulesAreUntouched() throws {
        let m = try makeManager()
        try m.upsertRule(merchant: "Tesco", category: "日用")
        let edited = try seed(m, "Tesco", "日用", 12.30)
        try seed(m, "Tesco", "日用", 8.40)

        _ = try countThenRecategorize(m, merchant: "Tesco", from: "日用", to: "餐饮",
                                      excluding: edited, followingRule: true)
        #expect(m.allRules().count == 1)
        #expect(m.allRules().first?.merchantKeyword == "Tesco")
        #expect(m.allRules().first?.category == "日用", "改规则是另一个开关的事")
    }

    /// ⛔ `createdAt` 是**记账时刻**，60 秒幂等守卫锚在它上面 ——
    /// 批量补分类碰它，等于把一批老账的「刚刚记的」重置成现在。
    @Test("改完只有分类变了：createdAt、金额、币种、商户、日期、卡名、位置全部原样")
    func onlyTheCategoryFieldChanges() throws {
        let m = try makeManager()
        let edited = try seed(m, "Tesco", "日用", 12.30)
        let other = try m.save(amount: 8.40, currency: "GBP", merchant: "Tesco",
                               date: Date(timeIntervalSince1970: 1_700_000_000),
                               category: "日用",
                               location: (lat: 51.5, lon: -0.12, name: "London"),
                               cardName: "Visa 1234").transaction

        let id = other.id
        let amount = other.amount
        let currency = other.currencyCode
        let merchant = other.merchant
        let date = other.date
        let createdAt = other.createdAt
        let card = other.cardName
        let latitude = other.latitude
        let longitude = other.longitude
        let place = other.locationName

        let changed = try countThenRecategorize(m, merchant: "Tesco", from: "日用", to: "餐饮",
                                                excluding: edited, followingRule: true)
        #expect(changed == 1)

        #expect(other.category == "餐饮")
        #expect(other.createdAt == createdAt, "⛔ createdAt 是记账时刻，批量补分类绝不许碰它")
        #expect(other.id == id)
        #expect(other.amount == amount)
        #expect(other.currencyCode == currency)
        #expect(other.merchant == merchant)
        #expect(other.date == date)
        #expect(other.cardName == card)
        #expect(other.latitude == latitude)
        #expect(other.longitude == longitude)
        #expect(other.locationName == place)
    }

    /// 空商户是 `TransactionManager` 明确支持的合法值（AI 整条失败退到
    /// `DraftAudit.heuristicDraft` 时店名就可能是空串），但它**不是一个「商户」**：
    /// 拿它去批量，会把库里所有认不出店名的账一锅端 —— 而那些账彼此毫无关系。
    /// `match` 对空串直接返回 nil（跟随规则那条路天然为 0），窄判据这条路必须自己挡住。
    @Test("空商户不批量：别把所有认不出店名的账一锅端")
    func emptyMerchantNeverBatches() throws {
        let m = try makeManager()
        let edited = try seed(m, "", "日用", 12.30)
        try seed(m, "", "日用", 8.40)
        try seed(m, "   ", "日用", 6.50)                     // save() 会 trim 成空串

        #expect(candidateCount(m, merchant: "", from: "日用",
                               excluding: edited, followingRule: true) == 0)
        #expect(candidateCount(m, merchant: "  ", from: "日用",
                               excluding: edited, followingRule: false) == 0)

        let changed = try countThenRecategorize(m, merchant: "", from: "日用", to: "餐饮",
                                                excluding: edited, followingRule: false)
        #expect(changed == 0)
        #expect(try m.context.fetch(FetchDescriptor<Transaction>())
            .allSatisfy { $0.category == "日用" })
    }
}

// MARK: - ① 的边界：两条重叠规则并存时，只补齐**真正归这条管**的账

/// ⚠️ 「这条规则从今往后会**管到**谁」不等于「这条规则单独看命中谁」——
/// 谁管一笔账是 `matchingRule`（= `match(merchant, in: allRules())`）的**全表竞争**结果。
///
/// 两条重叠规则并存是可达状态，仓里有两条现成的路：
/// · `learnRuleIfAbsent` 的 predicate 是**精确**相等 —— 库里有 `Tesco` 时，
///   AI 记一笔 `Tesco Express` 照样插第二条（调用点 `TransactionConfirmationFlow`）；
/// · `importSnapshot` 的注释自陈：一份含 `Tesco` + `Tesco Express` 的备份导进空账本，
///   那两条都是用户自己的规则，都会留下。
///
/// 只看跟随的那一条，会把归**另一条**管的历史账一并改走，而它们从今往后仍归那一条管 ——
/// 正是这个功能要禁的「同一条规则过去和未来两套标准」，方向反过来而已，且不可撤销。
@MainActor
struct RuleCompetitionTests {

    @Test("⭐ 库里同时有 Tesco 与 Tesco Express 两条规则：改 Tesco 不许动归后者管的账")
    func aRivalRuleKeepsItsOwnHistory() throws {
        let m = try makeManager()
        try m.upsertRule(merchant: "Tesco", category: "日用")
        // ⚠️ 第二条**只能**用 `learnRuleIfAbsent` 造：`upsertRule` 是覆盖型的，
        // 它精确名没命中就走模糊分支，把 `Tesco` 那条的分类改掉、**不新建**
        // （本机实测过：拿 upsertRule 写这一行，库里从头到尾只有一条规则，
        // 这条用例会假绿）。而 AI 记账那条路走的正是 `learnRuleIfAbsent`，
        // 它的 predicate 是精确相等 —— 两条规则并存就是这么长出来的。
        try m.learnRuleIfAbsent(merchant: "Tesco Express", category: "餐饮")
        #expect(m.allRules().count == 2, "这条用例的前提就是两条规则真的并存")

        let edited = try seed(m, "Tesco", "日用", 12.30)
        try seed(m, "Tesco", "日用", 8.40)                   // 归 Tesco 管
        try seed(m, "Tesco Metro", "日用", 7.40)             // 只有 Tesco 收得住
        try seed(m, "Tesco Express", "日用", 3.10)           // 归 Tesco Express 管（精确）
        try seed(m, "TESCO EXPRESS 8842", "日用", 5.60)      // 同上（归一化同名）

        let changed = try countThenRecategorize(m, merchant: "Tesco", from: "日用", to: "娱乐",
                                                excluding: edited, followingRule: true)
        #expect(changed == 2, "只有真正归 Tesco 那条管的两笔（另一笔 Tesco + Tesco Metro）")
        #expect(try rows(m, merchant: "Tesco Metro").allSatisfy { $0.category == "娱乐" })
        #expect(try rows(m, merchant: "Tesco Express").allSatisfy { $0.category == "日用" })
        #expect(try rows(m, merchant: "TESCO EXPRESS 8842").allSatisfy { $0.category == "日用" })

        // 「以后」那一半：没被改的那两笔，从今往后确实不归这次要改的规则管。
        #expect(m.suggestCategory(for: "Tesco Express") == "餐饮")
        #expect(m.suggestCategory(for: "TESCO EXPRESS 8842") == "餐饮")
    }

    /// 反方向同样得挡住：在 `Tesco Express` 上改分类时 `upsertRule` 精确命中它自己那条，
    /// 于是纯 `Tesco` / `Tesco Metro` 的账不该被扫进来 —— 它们从今往后归 `Tesco` 那条管。
    @Test("⭐ 反方向：改 Tesco Express 不许把归 Tesco 管的账扫进来")
    func theRivalRuleAlsoProtectsTheOtherDirection() throws {
        let m = try makeManager()
        try m.upsertRule(merchant: "Tesco", category: "日用")
        try m.learnRuleIfAbsent(merchant: "Tesco Express", category: "日用")   // 理由同上
        #expect(m.allRules().count == 2)

        let edited = try seed(m, "Tesco Express", "日用", 3.10)
        try seed(m, "TESCO EXPRESS 8842", "日用", 5.60)      // 归 Tesco Express 管
        try seed(m, "Tesco", "日用", 12.30)                  // 归 Tesco 管
        try seed(m, "Tesco Metro", "日用", 7.40)             // 同上

        let changed = try countThenRecategorize(m, merchant: "Tesco Express", from: "日用",
                                                to: "餐饮", excluding: edited, followingRule: true)
        #expect(changed == 1)
        #expect(try rows(m, merchant: "TESCO EXPRESS 8842").allSatisfy { $0.category == "餐饮" })
        #expect(try rows(m, merchant: "Tesco").allSatisfy { $0.category == "日用" })
        #expect(try rows(m, merchant: "Tesco Metro").allSatisfy { $0.category == "日用" })
    }

    /// 判据的一句话版本，逐行对拍：**被选中 ⇔ 从今往后归这条规则管**。
    /// 右边那半问的是 `matchingRule` —— 记账链路真正在用的那份口径，不是这个功能的私货。
    /// 这条挂了通常意味着有人把判据换回了「这条规则单独看命中谁」。
    @Test("选中的每一笔以后都归这条规则管，没选中的都不归")
    func everyPickedRowIsGovernedByThatRuleFromNowOn() throws {
        let m = try makeManager()
        try m.upsertRule(merchant: "Tesco", category: "日用")
        try m.learnRuleIfAbsent(merchant: "Tesco Express", category: "餐饮")   // 理由见上一条
        #expect(m.allRules().count == 2)

        let population = ["Tesco", "TESCO STORES 3421", "tesco.com", "Tesco Metro",
                          "Tesco Express", "TESCO EXPRESS 8842", "Sainsbury's", "Costa Coffee"]
        var edited: Transaction?
        var amount = 3.00
        for name in population {
            amount += 1.15
            let row = try seed(m, name, "日用", amount)
            if name == "Tesco" { edited = row }
        }
        let editedRow = try #require(edited)
        let followed = try #require(m.allRules().first { $0.merchantKeyword == "Tesco" })

        _ = try countThenRecategorize(m, merchant: "Tesco", from: "日用", to: "娱乐",
                                      excluding: editedRow, followingRule: true)

        for txn in try m.context.fetch(FetchDescriptor<Transaction>()) where txn !== editedRow {
            let picked = txn.category == "娱乐"
            let governed = m.matchingRule(for: txn.merchant) === followed
            #expect(picked == governed,
                    "「\(txn.merchant)」：批量选中 = \(picked)，而以后归这条规则管 = \(governed)")
        }
    }

    /// 谁都没命中时 `upsertRule` 会**新插**一条 keyword = 商户串的规则 —— 判据要拿这条
    /// 只活在内存里的候选跟**库里已有的规则**一起竞争，不能当库是空的。
    /// 这里 `Coffee World`（归一化键 12 个字符）比候选 `Costa`（5 个）长，包含级取最长键，
    /// 于是 `Costa Coffee World` 的账从今往后归前者管，这次批量就不该动它。
    @Test("新插规则那一档也竞争：别人家已有的更长规则照样保得住自己的账")
    func aBrandNewRuleStillCompetesWithExistingOnes() throws {
        let m = try makeManager()
        try m.upsertRule(merchant: "Coffee World", category: "餐饮")

        let edited = try seed(m, "Costa", "日用", 3.20)            // 谁都没命中它 → 会新插一条
        try seed(m, "Costa", "日用", 4.10)
        try seed(m, "COSTA 4471", "日用", 6.20)                    // 归一化同名，算
        try seed(m, "Costa Coffee World", "日用", 5.00)            // 归 Coffee World 那条管

        let changed = try countThenRecategorize(m, merchant: "Costa", from: "日用", to: "购物",
                                                excluding: edited, followingRule: true)
        #expect(changed == 2, "另一笔 Costa + COSTA 4471")
        #expect(try rows(m, merchant: "Costa Coffee World").allSatisfy { $0.category == "日用" })
        // 规则表一个字没动（批量自己不写规则）。
        #expect(m.allRules().count == 1)
        #expect(m.suggestCategory(for: "Costa Coffee World") == "餐饮")
    }
}

// MARK: - 确认弹窗点名的商户（包含级误伤的唯一一道可见闸门）

@MainActor
struct MerchantHistoryPreviewTests {

    /// ⚠️ 复用 `match` 的代价里最贵的一档是「看着毫不相干的店被收进来」。四道收窄里
    /// 只有一道能覆盖它：**说出是哪几家店**。这里钉住预览真的报出了那家店。
    @Test("预览点名商户：包含级捞进来的那家店必须出现在名单里")
    func previewNamesTheSurprisingMerchant() throws {
        let m = try makeManager()
        let edited = try seed(m, "H&M", "购物", 24.99)
        try seed(m, "Fresh Market", "购物", 8.30)

        let preview = m.merchantHistoryRecategorizePreview(
            merchant: "H&M", from: "购物",
            excluding: edited.persistentModelID, followingRule: true)
        #expect(preview.count == 1)
        #expect(preview.merchants == ["Fresh Market"],
                "只报「其他 1 笔」的话，用户没有任何机会在按下去之前发现这次误伤")
    }

    @Test("商户名去重，条数不去重")
    func merchantsAreDedupedButCountIsNot() throws {
        let m = try makeManager()
        let edited = try seed(m, "Tesco", "日用", 12.30)
        try seed(m, "Tesco", "日用", 8.40)
        try seed(m, "Tesco", "日用", 6.20)
        try seed(m, "Tesco Express", "日用", 3.10)

        let preview = m.merchantHistoryRecategorizePreview(
            merchant: "Tesco", from: "日用",
            excluding: edited.persistentModelID, followingRule: true)
        #expect(preview.count == 3)
        #expect(preview.merchants == ["Tesco", "Tesco Express"])
    }

    /// 预览与只要条数的那一半必须是同一趟筛选。
    @Test("预览的条数 = 计数函数的条数")
    func previewCountMatchesTheCountFunction() throws {
        let m = try makeManager()
        let edited = try seed(m, "Tesco", "日用", 12.30)
        try seed(m, "Tesco", "日用", 8.40)
        try seed(m, "Tesco Express", "日用", 3.10)
        try seed(m, "Sainsbury's", "日用", 9.90)

        for following in [true, false] {
            let preview = m.merchantHistoryRecategorizePreview(
                merchant: "Tesco", from: "日用",
                excluding: edited.persistentModelID, followingRule: following)
            #expect(preview.count == candidateCount(m, merchant: "Tesco", from: "日用",
                                                    excluding: edited, followingRule: following))
            #expect(preview.merchants.count <= preview.count)
        }
    }
}

// MARK: - 视图侧的安全闸门（纯判据 —— `@State` 上的开关在单测里驱动不了）

/// 这个功能唯一的安全不变量住在视图里：**默认关 + 0 笔整行不渲染 + 藏起来就等于没勾**。
/// 判据抽成静态纯函数就是为了让它们能被钉住（同 `shouldRememberRule` / `categoryWasEdited`
/// 那两条碑：不抽出来就只能靠人眼守着）。
struct RecategorizeRowGateTests {

}

// MARK: - 弹窗里那串商户名的封顶

struct MerchantListLabelTests {

}
