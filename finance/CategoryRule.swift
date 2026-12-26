//
//  CategoryRule.swift
//  finance
//
//  Created by Mingzhou Li on 02/12/2025.
//
//  v7 起叫「掌柜的规则」（57 / 59 屏）：商家 → 店。
//

import Foundation
import SwiftData

@Model
final class CategoryRule {
    /// 规则的身份（v7 新增，契约 §1.5）：回执撤销按它找行（`UndoOp.deleteRule(id:)` / `patchRule`）。
    /// 1.0 这张表没有 id —— v7 是全新的库，不涉及回填。
    var id: UUID = UUID()
    var merchantKeyword: String // 比如 "Tesco"
    var category: String        // 店名（`TransactionCategory.name`，默认店是英文规范名）

    // MARK: - v7（StreetSchemaV1，契约 §1.2）—— 纯加法、全部带默认值

    /// 你定的（true）/ 掌柜学的（false）。
    var isUserDefined: Bool = false
    var createdAt: Date = Date.now
    /// 用过几次（57 屏「用过 41 次」）。
    var hitCount: Int = 0

    init(merchantKeyword: String,
         category: String,
         id: UUID = UUID(),
         isUserDefined: Bool = false,
         createdAt: Date = .now,
         hitCount: Int = 0) {
        self.id = id
        self.merchantKeyword = merchantKeyword
        self.category = category
        self.isUserDefined = isUserDefined
        self.createdAt = createdAt
        self.hitCount = hitCount
    }
}
