//
//  ShopScreenSupport.swift
//  finance · v7 U5 店 —— 这一组屏共用的几样小东西
//
//  · `ShopPickContext`：33 选一家店打开前「现在选的是哪家」（`STShopPickPurpose` 只带用途、不带当前值）。
//  · `ShopNav`：返回头左边那几个字（跟着来路走：从街区进来写「街区」、从设置进来写「设置」）。
//  · `ShopMockupState`：`-v7Screen` 实拍时把弹层 / 页里「用户已经打了一半的字」摆成稿图那样（只有 MockupScreensU5 写）。
//  · `ShopChangeToken`：页面什么时候该重新取数（店表 + 回执表的指纹：任何一次引擎写入都会记回执）。
//

import Foundation
import SwiftData
import SwiftUI

// MARK: - 33 选店：打开它的那一页先说「现在是哪家」

@MainActor
enum ShopPickContext {
    private static var selected: [STShopPickPurpose: UUID] = [:]

    /// 打开 `router.present(.pickShop(purpose))` 之前调：弹层里这家预先选中、排在第一行。
    /// U2（进店页的 SHOP）/ U9（账单的换店）想要预选也调它。
    static func preselect(_ shopID: UUID?, for purpose: STShopPickPurpose) {
        selected[purpose] = shopID
    }

    static func current(for purpose: STShopPickPurpose) -> UUID? { selected[purpose] }
}

// MARK: - 返回头的字

@MainActor
enum ShopNav {

    /// `route` 在当前频道的栈里前一页是什么 ⇒ 返回头写什么。找不到（例：转场中途）用 `fallback`。
    static func backLabel(router: AppRouter, for route: STRoute, fallback: String,
                          context: ModelContext, lang: String = AppLanguage.current) -> String {
        let path = router.path
        guard let index = path.lastIndex(of: route) else { return fallback }
        guard index > 0 else { return channelName(router.backLabelChannel, lang: lang) }
        switch path[index - 1] {
        case .settings: return L("设置", "Settings", lang)
        case .shops: return L("店", "Shops", lang)
        case .shop(let id):
            return ShopsEngine.shop(id: id, context: context).map { ShopCopy.name($0, lang: lang) } ?? L("店", "Shops", lang)
        case .merge: return L("合并", "Merge", lang)
        case .newShop: return L("开新店", "New shop", lang)
        case .statement: return L("月结单", "Statement", lang)
        case .search: return L("搜索", "Search", lang)
        case .history: return L("回执", "History", lang)
        case .rules, .rule: return L("掌柜的规则", "Keeper's rules", lang)
        case .bills, .bill: return L("固定账单", "Fixed bills", lang)
        case .receipt: return L("小票", "Receipt", lang)
        case .street: return L("街区", "Street", lang)
        default: return L("返回", "Back", lang)
        }
    }

    static func channelName(_ ch: STChannel, lang: String = AppLanguage.current) -> String {
        switch ch {
        case .street: return L("街区", "Street", lang)
        case .board: return L("告示", "Board", lang)
        case .ledger: return L("账本", "Ledger", lang)
        case .keeper: return L("掌柜", "Keeper", lang)
        }
    }
}

// MARK: - 实拍摆位（只有 MockupScreensU5 写）

@MainActor
enum ShopMockupState {
    /// 41：金额框里已经打的数（稿图「150」）。
    static var limitDraft: String?
    /// 32：NAME 里已经打的字（稿图「咖啡馆」/「Café」）。
    static var renameDraft: String?
    /// 36：提起的那家店 + 虚线落点在第几个（稿图：吃饭提起来，落点在咖啡和日用之间 = 1）。
    static var reorderPreview: (lifted: UUID, hole: Int)?
    /// 24：表单里已经填好的（稿图：健身 · 哑铃 · 「健身房、PureGym」）。
    static var newShopDraft: (name: String, icon: String, guess: String)?
    /// 30 / 33：「并进这家」（稿图吃饭铺；不给就用 `ShopsEngine.suggestedTarget`）。
    static var mergeTarget: UUID?

    static func reset() {
        limitDraft = nil; renameDraft = nil; reorderPreview = nil; newShopDraft = nil; mergeTarget = nil
    }
}

// MARK: - 什么时候重新取数

/// 页面重新取数的指纹：店表每一行的（名字 · 顺序 · 关没关 · 额度 · 图标）+ 回执表（条数、最新一条、撤销了几条）。
/// 引擎的每一次写入都记一条回执（`HistoryEngine.record`），撤销会改 `undoneAt` 再记一条 —— 所以盯这两张表就够了。
struct ShopChangeToken: Equatable {
    var value: String

    init(shops: [TransactionCategory], history: [ChangeRecord]) {
        var s = ""
        for c in shops.sorted(by: { $0.sortOrder != $1.sortOrder ? $0.sortOrder < $1.sortOrder : $0.name < $1.name }) {
            s += "\(c.id.uuidString.prefix(8))\(c.name)\(c.sortOrder)\(c.isClosed ? 1 : 0)\(c.monthlyLimit ?? -1)\(c.iconName)|"
        }
        let undone = history.filter { $0.undoneAt != nil }.count
        s += "#\(history.count)·\(history.first?.id.uuidString ?? "")·\(undone)"
        value = s
    }
}
