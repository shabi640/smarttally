//
//  AppRouterDuo.swift
//  finance · v7 导航壳 · iPhone Duo 适配（单元 D2：路由的两格语义）
//
//  这一页放 `AppRouter` 两格语义用到的**类型**和**纯判据**；`AppRouter` 的存储属性与碰它们的方法留在 `AppRouter.swift`
//  （`@Observable` 的存储属性只能在类体里，`private` 的又不能给别的文件的 extension 用）。
//
//  归属：`STArrangement`（排法）与 `STPaneRole`（哪一格）归路由（D2）；`STLayoutModel` / `STPosture` 等「现在是哪种样子」的姿态类型
//  归 D1 的文件（契约 `docs/v7/duo/CONTRACT.md` §2），这里不定义它们。Duo 的壳把姿态换成排法再调 `AppRouter.setArrangement(_:)`。
//
//  ⛔ 普通 iPhone（一格）下这一页的东西一概不起作用（RULINGS G3-1）。
//

import Foundation

// MARK: - 排法与格

/// 路由看的排法：一格还是两格。`dual` 包含内屏横着的左右两格和竖着的上下两格，路由不分。
enum STArrangement: Hashable, Sendable {
    /// 一格：普通 iPhone、Duo 的外屏 / 分屏 / 兜底。路由的行为与 D2 之前逐字相同。
    case single
    /// 两格：App 格（右格 / 上格）+ 掌柜格（左格 / 下格）。
    case dual
}

/// 两格里的哪一格。
enum STPaneRole: Hashable, Sendable {
    /// App 格：街区 / 告示 / 账本和它们的子页，以及掌柜带去的页。
    case main
    /// 掌柜格：掌柜对话（`KeeperHome`）、掌柜条、掌柜自己的确认小票。
    case keeper
}

extension STSheet {
    /// 这张弹层两格时默认开在哪一格（RULINGS G3-3、G3-6）：只有掌柜自己的确认小票开在掌柜格，其余（包括掌柜「带你去」开出来的）都在 App 格。
    /// ⛔ 用 `switch` 穷举、不写 `default`：以后加弹层，编译器会逼着人想一下它该开在哪一格。
    var preferredPane: STPaneRole {
        switch self {
        case .keeperConfirm:
            return .keeper
        case .limit, .rename, .pickShop, .closeShop, .billDay, .deleteBill, .note, .time, .vaultSave, .incomeAdd, .newGoal,
             .deleteEntry, .dueBill, .pickEntryShop, .amount, .power, .period, .tags, .taxExport, .exportBackup, .reorderShops:
            return .main
        }
    }
}

// MARK: - 掌柜格里有没付的草稿卡

extension AppRouterEffects {
    /// 会话流里有没有一张还没付（`state` 仍是 pending）的草稿卡。「两格 → 一格」第 ④ 条用它判断要不要露掌柜对话（契约 §3.3）。
    /// 只看草稿卡（`.draft`）；确认小票、同意卡不算。
    @MainActor
    static func hasUnpaidDraft(in chat: KeeperChat) -> Bool {
        chat.turns.contains { turn in
            turn.blocks.contains { block in
                if case .draft(let card) = block { return card.state.isPending }
                return false
            }
        }
    }
}
