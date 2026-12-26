//
//  RuleConflictTests.swift
//  financeTests
//
//  钉住「手写一条分类规则时，它和已有规则撞成什么样」这件事的三态判定，
//  以及规则表里历史重复行的一次性清理。
//
//  背景：`upsertRule` 是**覆盖型**的，而它的第二个覆盖分支静默得离谱 ——
//  在规则页写「Tesco Express → 餐饮」，落地的既不是一条新规则、也不是报错，
//  而是**已有的「Tesco → 日用」被改成了餐饮**：从此每一笔 Tesco 都归餐饮，
//  而规则列表里根本没有多出「Tesco Express」。用户按了保存、看见列表变了一行，
//  没有任何地方告诉他刚才改掉的是另一家店。
//
//  所以判定必须满足两件事，这个文件分别钉住：
//   ① 判据只有一份 —— 冲突判定复用 `TransactionManager.match`（三级归一化的唯一实现），
//     于是「弹窗说会改哪一条」和「保存真的改了哪一条」不可能分家（`…ConsequenceTests`
//     就是拿真的 `upsertRule` 跑一遍，逐条对上）；
//   ② 清理只碰**完全等价**的重复 —— 同键**异类**是真冲突，程序不许替用户挑一条。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@MainActor
private func makeManager() throws -> TransactionManager {
    let schema = Schema(versionedSchema: StreetSchemaV1.self)
    let container = try ModelContainer(
        for: schema,
        configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
    return TransactionManager(context: ModelContext(container))
}

/// 判定结果是带关联值的 enum（关联的是 SwiftData 的活对象，构不成 Equatable），
/// 断言一律经这三个拆包器 —— 每条测试都在问「是哪一种 + 点名的是谁」。
private func asNoConflict(_ conflict: TransactionManager.RuleConflict) -> Bool {
    if case .noConflict = conflict { return true }
    return false
}

private func asSameKeyword(_ conflict: TransactionManager.RuleConflict) -> CategoryRule? {
    if case .sameKeyword(let existing) = conflict { return existing }
    return nil
}

private func asOverlapping(
    _ conflict: TransactionManager.RuleConflict
) -> (willRewrite: CategoryRule, alsoOverlapping: [CategoryRule])? {
    if case .overlapping(let willRewrite, let others) = conflict { return (willRewrite, others) }
    return nil
}

// MARK: - 三态判定（纯函数，不碰库）

struct RuleConflictDetectionTests {

    // MARK: 无冲突

    @Test("八竿子打不着的商户 → 不打扰，保存会老老实实新建一条")
    func unrelatedMerchantIsNoConflict() {
        let rules = [CategoryRule(merchantKeyword: "Netto", category: "日用")]
        #expect(asNoConflict(TransactionManager.ruleConflict(
            merchant: "Aldi", category: "日用", in: rules)))
    }

    @Test("规则表是空的 → 不打扰")
    func emptyRuleTableIsNoConflict() {
        #expect(asNoConflict(TransactionManager.ruleConflict(
            merchant: "Aldi", category: "日用", in: [])))
    }

    @Test("同一条规则、同一个分类 → 保存什么都不会变，不值得拦一下")
    func sameKeywordSameCategoryIsNoConflict() {
        let rules = [CategoryRule(merchantKeyword: "Tesco", category: "日用")]
        #expect(asNoConflict(TransactionManager.ruleConflict(
            merchant: "Tesco", category: "日用", in: rules)))
    }

    /// `upsertRule` 会走 `canonicalCategoryName` 把 "food" 折回已有的 "Food"，
    /// 也就是保存下去**一个字节都不会变**。这里拦一下就是纯噪音。
    @Test("分类只是大小写不同 → 也算没变（写入侧会折回已有拼写）")
    func categoryCaseDifferenceIsNoConflict() {
        let rules = [CategoryRule(merchantKeyword: "Tesco", category: "Food")]
        #expect(asNoConflict(TransactionManager.ruleConflict(
            merchant: "Tesco", category: "food", in: rules)))
    }

    /// 钉住 `match` 的现状（见 `NormalizeMerchantTests`）：整串都是数字的名字
    /// 归一化成空串，第二三级直接放弃。冲突判定跟着它走，不自己发明一套。
    @Test("归一化成空串的商户名（纯数字）→ 判不出冲突，跟 match 同一个现状")
    func namesThatNormaliseToNothingAreNoConflict() {
        let rules = [CategoryRule(merchantKeyword: "0800 123 456", category: "日用")]
        #expect(asNoConflict(TransactionManager.ruleConflict(
            merchant: "1010", category: "餐饮", in: rules)))
    }

    // MARK: ① 同键

    @Test("同一个商户已经有规则、分类不同 → 点名那一条，让用户确认改写")
    func sameKeywordDifferentCategoryAsksFirst() throws {
        let tesco = CategoryRule(merchantKeyword: "Tesco", category: "日用")
        let hit = try #require(asSameKeyword(TransactionManager.ruleConflict(
            merchant: "Tesco", category: "餐饮", in: [tesco])))
        #expect(hit === tesco)
    }

    @Test("大小写/标点不同但归一化后同键 → 一样算同键，不算「重叠」")
    func normalisedSameKeywordCountsAsSameKeyword() throws {
        let tesco = CategoryRule(merchantKeyword: "Tesco", category: "日用")
        let hit = try #require(asSameKeyword(TransactionManager.ruleConflict(
            merchant: "TESCO!", category: "餐饮", in: [tesco])))
        #expect(hit === tesco)
    }

    // MARK: ② 模糊重叠

    /// 本文件存在的理由那一条：用户以为在给分店建规则，实际上改的是总店那条。
    @Test("新键更长、被已有的短规则吞掉 → 报重叠，并点名真正会被改写的那条")
    func longerKeywordIsSwallowedByTheShorterRule() throws {
        let tesco = CategoryRule(merchantKeyword: "Tesco", category: "日用")
        let overlap = try #require(asOverlapping(TransactionManager.ruleConflict(
            merchant: "Tesco Express", category: "餐饮", in: [tesco])))
        #expect(overlap.willRewrite === tesco)
        #expect(overlap.alsoOverlapping.isEmpty)
    }

    /// 反方向同样致命：写一条更通用的规则，改掉的是那条更具体的。
    @Test("新键更短、会改写更长的已有规则 → 同样报重叠")
    func shorterKeywordRewritesTheLongerRule() throws {
        let coopers = CategoryRule(merchantKeyword: "Coopers Bar", category: "餐饮")
        let overlap = try #require(asOverlapping(TransactionManager.ruleConflict(
            merchant: "Coop", category: "日用", in: [coopers])))
        #expect(overlap.willRewrite === coopers)
    }

    @Test("多条重叠时：会被改写的那条单独拎出来，其余的点名，不相干的不点名")
    func otherOverlappingRulesGetNamedButUnrelatedOnesDont() throws {
        let coop = CategoryRule(merchantKeyword: "Coop", category: "日用")
        let pronto = CategoryRule(merchantKeyword: "Coop Pronto", category: "交通")
        let netto = CategoryRule(merchantKeyword: "Netto", category: "日用")

        let overlap = try #require(asOverlapping(TransactionManager.ruleConflict(
            merchant: "Coop Pronto Bahnhof", category: "餐饮", in: [coop, pronto, netto])))

        // 三级匹配取最长键 → 真正被改写的是 Coop Pronto。
        #expect(overlap.willRewrite === pronto)
        #expect(overlap.alsoOverlapping.count == 1)
        #expect(overlap.alsoOverlapping.first === coop)
        #expect(!overlap.alsoOverlapping.contains { $0 === netto })
    }

    // MARK: 编辑态

    /// 编辑态的商户框是锁死的，命中的必然是它自己 —— 这时候弹一句
    /// 「已有规则 X，保存会改成 X」是纯粹的胡说八道。
    @Test("改自己那一条不算冲突（编辑态永远不该弹窗）")
    func editingItsOwnRuleIsNotAConflict() {
        let tesco = CategoryRule(merchantKeyword: "Tesco", category: "日用")
        #expect(asNoConflict(TransactionManager.ruleConflict(
            merchant: "Tesco", category: "餐饮", in: [tesco], editing: tesco)))
    }

    @Test("编辑态下，自己不会出现在「其余重叠规则」的名单里")
    func theEditedRuleIsNeverListedAsCollateral() throws {
        let coop = CategoryRule(merchantKeyword: "Coop", category: "日用")
        let coopers = CategoryRule(merchantKeyword: "Coopers Bar", category: "餐饮")
        // 编辑 Coop 那条、但商户框被人为改长（正常 UI 上不可能，锁着）——
        // 判定仍要把「自己」摘掉，只报真正会被殃及的那条。
        let overlap = try #require(asOverlapping(TransactionManager.ruleConflict(
            merchant: "Coopers Bar Annex", category: "餐饮", in: [coop, coopers], editing: coop)))
        #expect(overlap.willRewrite === coopers)
        #expect(overlap.alsoOverlapping.isEmpty)
    }
}

// MARK: - 弹窗说的 = 保存真做的

/// 判定是拿 `match` 算的、写入是 `upsertRule` 干的，两者必须逐条对上。
/// 这一组不测判定本身，测的是「判定所预告的后果确实会发生」——
/// 一旦哪天有人给 `upsertRule` 换了分支，这里会先挂。
struct RuleConflictConsequenceTests {

    @Test("重叠档：保存**真的**不新建，改的是被点名的那一条")
    @MainActor
    func overlappingSaveRewritesTheNamedRuleAndAddsNothing() throws {
        let m = try makeManager()
        try m.upsertRule(merchant: "Tesco", category: "日用")

        let before = m.allRules()
        let overlap = try #require(asOverlapping(TransactionManager.ruleConflict(
            merchant: "Tesco Express", category: "餐饮", in: before)))
        #expect(overlap.willRewrite.merchantKeyword == "Tesco")

        // 用户在弹窗里按了「仍然保存」。
        try m.upsertRule(merchant: "Tesco Express", category: "餐饮")

        let after = m.allRules()
        #expect(after.count == 1)                       // 没有新规则 —— 正是要提前说的那件事
        #expect(after.first?.merchantKeyword == "Tesco") // keyword 原封不动
        #expect(after.first?.category == "餐饮")          // 被改掉的是它的分类
    }

    @Test("同键档：保存改的就是被点名的那一条，条数不变")
    @MainActor
    func sameKeywordSaveReplacesThatRule() throws {
        let m = try makeManager()
        try m.upsertRule(merchant: "Tesco", category: "日用")

        let hit = try #require(asSameKeyword(TransactionManager.ruleConflict(
            merchant: "Tesco", category: "餐饮", in: m.allRules())))
        #expect(hit.merchantKeyword == "Tesco")

        try m.upsertRule(merchant: "Tesco", category: "餐饮")

        #expect(m.allRules().count == 1)
        #expect(m.allRules().first?.category == "餐饮")
    }

    /// 判定内部会造一条**候选规则**当作「反着问一遍 match」的载体。
    /// 它绝不能溜进库里 —— 一次「按了取消」的判定要是留下一条规则，
    /// 那就是这个功能自己变成了它要防的那种静默写入。
    @Test("判定不写库：算完冲突再取消，规则表一条不多")
    @MainActor
    func judgingAConflictNeverInsertsAnything() throws {
        let m = try makeManager()
        try m.upsertRule(merchant: "Tesco", category: "日用")

        _ = TransactionManager.ruleConflict(merchant: "Tesco Express",
                                            category: "餐饮",
                                            in: m.allRules())
        _ = TransactionManager.ruleConflict(merchant: "Aldi", category: "日用", in: m.allRules())
        try? m.context.save()

        #expect(m.allRules().count == 1)
        #expect(m.allRules().first?.category == "日用")
    }
}

// MARK: - 历史重复行的一次性清理

struct DuplicateRuleCleanupTests {

    /// `upsertRule` 只收得掉**精确同名**的重复行，归一化同键的收不掉；
    /// 导入合并、以及更早版本的写入路径都可能留下这种行。
    @MainActor
    private func insertRaw(_ manager: TransactionManager, _ keyword: String, _ category: String) {
        manager.context.insert(CategoryRule(merchantKeyword: keyword, category: category))
    }

    @Test("三条完全等价的重复 → 删两条，留一条，匹配照旧")
    @MainActor
    func threeEquivalentDuplicatesCollapseToOne() throws {
        let m = try makeManager()
        insertRaw(m, "Tesco", "日用")
        insertRaw(m, "TESCO", "日用")
        insertRaw(m, "Tesco.", "日用")
        insertRaw(m, "Netto", "日用")     // 不相干的，别跟着遭殃
        try? m.context.save()

        #expect(try m.dedupeExactDuplicateRules() == 2)

        let rules = m.allRules()
        #expect(rules.count == 2)
        #expect(rules.filter { TransactionManager.normalizeMerchant($0.merchantKeyword) == "tesco" }.count == 1)
        #expect(rules.contains { $0.merchantKeyword == "Netto" })
        // 留下来的那条还得真的管用（这才是「行为零变化」的意思）。
        #expect(m.suggestCategory(for: "TESCO STORES 3421") == "日用")
    }

    /// 这一条是整个清理的边界：**同键异类不动**。
    /// 两条互相矛盾的规则是用户自己写下的两次表态，程序替他挑一条 = 静默丢掉一次表态。
    /// 让它们留在规则页上被看见，是这次改动刻意选的方向。
    @Test("同键但分类不同 → 一条都不删（那是真冲突，留给用户处理）")
    @MainActor
    func sameKeywordDifferentCategoryIsLeftAlone() throws {
        let m = try makeManager()
        insertRaw(m, "Tesco", "日用")
        insertRaw(m, "TESCO", "餐饮")
        try? m.context.save()

        #expect(try m.dedupeExactDuplicateRules() == 0)
        #expect(m.allRules().count == 2)
    }

    @Test("幂等：再跑一次删 0 条，规则表一个字不变")
    @MainActor
    func runningItTwiceChangesNothingTheSecondTime() throws {
        let m = try makeManager()
        insertRaw(m, "Tesco", "日用")
        insertRaw(m, "TESCO", "日用")
        try? m.context.save()

        #expect(try m.dedupeExactDuplicateRules() == 1)
        let after = m.allRules().map { "\($0.merchantKeyword)→\($0.category)" }

        #expect(try m.dedupeExactDuplicateRules() == 0)
        #expect(m.allRules().map { "\($0.merchantKeyword)→\($0.category)" } == after)
    }

    @Test("空规则表上跑也不炸，返回 0")
    @MainActor
    func emptyTableIsFine() throws {
        let m = try makeManager()
        #expect(try m.dedupeExactDuplicateRules() == 0)
    }

    /// 归一化成空串的键（整串都是数字）彼此并不是「同一条规则」，
    /// 拿一个空键把它们全并掉是另一种静默丢数据。
    @Test("归一化成空串的商户名不参与合并")
    @MainActor
    func namesThatNormaliseToNothingAreNotMerged() throws {
        let m = try makeManager()
        insertRaw(m, "1010", "日用")
        insertRaw(m, "0800 123 456", "日用")
        try? m.context.save()

        #expect(try m.dedupeExactDuplicateRules() == 0)
        #expect(m.allRules().count == 2)
    }
}
