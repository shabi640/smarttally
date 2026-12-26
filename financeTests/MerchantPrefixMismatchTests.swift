//
//  MerchantPrefixMismatchTests.swift
//  financeTests
//
//  钉住三级匹配第三级（归一化**包含**）的长度下限：**两侧各卡一次**。
//
//  背景（2026-08-15 VF3，🔴 P1 静默错账）：包含是**双向**的
//  （`target.contains(key)` 与 `key.contains(target)`），而下限原来只写了
//  `hit.key.count >= 3` —— 在 `key.contains(target)` 那个方向上卡的是**长的那一串**，
//  等于没卡。后果不是「多命中一条无关规则」，而是**手动记账表单里逐字输入商户名时，
//  1~2 字的中间态会去撞规则键的任意子串**：
//    · 打 `Lidl` 的第一下 `l`、第二下 `li` 都被规则 `Netflix`（含 `l`、含 `li`）捞走；
//    · 打 `Ikea` 的第一下 `i` 同理。
//  而表单那一侧原来「只赋值不清空」，于是一次**瞬时**误配就永久留在分类格里，
//  用户此刻正盯着商户框、分类条多半还压在键盘下面 —— 实测落库 `Lidl|30.0|EUR|订阅`。
//
//  ⛔ 修法不是「只留 `target.contains(key)` 一个方向」：另一个方向是
//     「本机有 `Tesco Express`、用户打 `Tesco`」这条真实路径。
//     真正的证据长度是**两串里短的那一条**，所以判据是 `min(...) >= 3`。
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

@MainActor
@Suite("包含匹配的长度下限：两侧各一次")
struct MerchantPrefixMismatchTests {

    /// 复现器本体：逐字打 `Lidl`，每一个中间态都不许命中 `Netflix`。
    /// ⚠️ 这一串里 `l` / `li` 都是 `netflix` 的真子串 —— 旧判据全部命中。
    @Test("逐字输入的 1~2 字前缀不许撞上任何规则")
    func typingPrefixesNeverMatch() throws {
        let m = try makeManager()
        try m.upsertRule(merchant: "Netflix", category: "订阅")
        try m.upsertRule(merchant: "Tesco", category: "日用")

        for prefix in ["L", "Li", "l", "li", "I", "Ik", "i", "T", "Te", "e", "es"] {
            #expect(m.suggestCategory(for: prefix) == "Uncategorized",
                    "前缀「\(prefix)」不该命中任何规则")
        }
    }

    /// 打完整个名字仍然是「没有规则管它」—— 这才是用户期待的结果。
    @Test("打完 Lidl 仍然未分类")
    func fullNameStaysUncategorized() throws {
        let m = try makeManager()
        try m.upsertRule(merchant: "Netflix", category: "订阅")
        #expect(m.suggestCategory(for: "Lidl") == "Uncategorized")
        #expect(m.suggestCategory(for: "Ikea") == "Uncategorized")
    }

    /// 护栏一：`target.contains(key)` 方向不许被这次收紧误伤
    /// （商户名带门店号 / 后缀，规则键是短名）。
    @Test("商户名含规则键：照旧命中")
    func merchantContainsRuleKeyStillMatches() throws {
        let m = try makeManager()
        try m.upsertRule(merchant: "Tesco", category: "日用")
        #expect(m.suggestCategory(for: "TESCO STORES 3421") == "日用")
        #expect(m.suggestCategory(for: "Tesco Express Camden") == "日用")
    }

    /// 护栏二：`key.contains(target)` 方向也不许被误伤
    /// （本机存的是长键，用户打短名）—— 这正是那条「不能删掉一个方向」的路径。
    @Test("规则键含商户名：照旧命中")
    func ruleKeyContainsMerchantStillMatches() throws {
        let m = try makeManager()
        try m.upsertRule(merchant: "Tesco Express", category: "餐饮")
        #expect(m.suggestCategory(for: "Tesco") == "餐饮")
    }

    /// 边界：证据长度恰好 3 收、恰好 2 不收。两侧各测一格。
    @Test("下限就在 3：两个方向各一格")
    func boundaryAtThree() throws {
        let m = try makeManager()
        // key 短 target 长
        try m.upsertRule(merchant: "KFC", category: "餐饮")
        #expect(m.suggestCategory(for: "KFC Camden High St") == "餐饮")
        // target 短 key 长：`abc` 是 `abcdef` 的前缀（3 字，收）
        try m.upsertRule(merchant: "abcdef", category: "购物")
        #expect(m.suggestCategory(for: "abc") == "购物")
        // 2 字不收（旧判据会命中，因为 key `abcdef` 有 6 字）
        #expect(m.suggestCategory(for: "ab") == "Uncategorized")
    }

    /// 精确 / 归一化两级**不受**这次收紧影响 —— 短名建的规则仍然能被它自己命中。
    @Test("短规则键仍然能被精确命中")
    func exactMatchUnaffectedByLengthBound() throws {
        let m = try makeManager()
        try m.upsertRule(merchant: "Bo", category: "餐饮")
        #expect(m.suggestCategory(for: "Bo") == "餐饮")
        #expect(m.suggestCategory(for: "bo") == "餐饮")     // 归一化相等
        #expect(m.suggestCategory(for: "Bond Street") == "Uncategorized")  // 包含级不给过
    }
}
