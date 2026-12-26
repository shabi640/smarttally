//
//  AssistantPrefill.swift
//  finance · v7 AI 接口批 · 地基（契约 docs/v7/ai/AI-CONTRACTS.md §2.10；归属：总控）
//
//  「带着初值打开一页 / 一张弹层」的一次性交接槽。规格里凡是说「给页面加一个初值参数」的地方（`show_trend` 的占比开关、
//  `show_day` 的展开哪一天、`show_export` 的预选格式、`propose_shop`（开店、改名、合并 —— 合并那格是第四轮 W3 加的）/ `propose_bill` / `propose_vault` /
//  `propose_iou` / `propose_setting` / `propose_warranty` 的预填），都走这里，⛔ 不去改 `STRoute` / `STSheet` 的 case
//  （那两个枚举一改，三十几处 switch 跟着动；这一批只给 `STRoute` 加了 `search(SearchFilterState?)` 和 `help(id:)`）。
//
//  写法照稿图用的 `LedgerMockupState`：展示出口 / 写接口在跳页面之前放进去，那一页 `onAppear` 取走并清掉
//  （取走即清 —— 用户自己再进那一页不会被上一次的预填缠上）。每个槽注明谁写、谁读。
//  ⚠️ 这里的值只是「页面上先填好的字」，不是写入：用户在那一页按了保存才写（规格 §6.2）。
//

import Foundation
import Observation

/// 「打开那天」的请求序号（iPhone Duo · D5b，D5-NOTES ⑥-1）：`AssistantPrefill.ledgerOpenDay` 每被放进一天（哪怕和上一次同一天）就 +1。
/// 要被观察：两格时右格已经是账本根页，`go(.ledger)` 不改 `channel`，账本根页看不到「切进账本」这一下，只能看这个序号知道又来了一条新请求。
/// 只有 `AssistantPrefill.ledgerOpenDay` 的 `didSet` 写它；取走（置 nil）不加。
@MainActor @Observable
final class LedgerOpenDayRequest {
    private(set) var serial = 0
    func bump() { serial &+= 1 }
}

@MainActor
enum AssistantPrefill {

    /// 账本根页打开时展开哪一天（`show_day` 的「打开那天」）。B1 写 → `LedgerHome` 读。
    /// 放进一天（非 nil）就让 `ledgerOpenDayRequest` +1（两格时账本根页靠它知道又来了新请求）；取走（置 nil）与 `reset()` 不加。
    static var ledgerOpenDay: String? {
        didSet { if ledgerOpenDay != nil { ledgerOpenDayRequest.bump() } }
    }
    /// 「打开那天」的请求序号（只读它的 `serial`；谁写见 `LedgerOpenDayRequest`）。
    static let ledgerOpenDayRequest = LedgerOpenDayRequest()

    /// 趋势页的占比开关（`show_trend` 的「打开趋势」）。B1 写 → `TrendPage` 读。
    static var trend: Trend?
    struct Trend: Hashable {
        var share: TrendShareMode
        var excludeFixed: Bool
    }

    /// 导出 / 备份弹层预选哪种格式（`show_export`：`csv` | `backup_json`；鞋盒的两种走 `STSheet.taxExport(taxYear:)`）。B1 写 → `ExportBackupSheet` 读。
    static var exportKind: String?

    /// 结账日弹层预选几号 / 主币种弹层预选哪个币种（`propose_setting`）。C2 写 → `PeriodSheet` / `HomeCurrencySheet` 读。
    static var billingDay: Int?
    static var homeCurrency: String?

    /// 开新店页预填（`propose_shop(create)`）。C3 写 → `NewShopPage` 读。
    static var newShop: NewShop?
    struct NewShop: Hashable {
        var name: String
        var limit: Double?
    }

    /// 改名弹层预填的新名字（`propose_shop(rename)`）。C3 写 → `RenameSheet` 读。
    static var renameShop: String?

    /// 合并页「并进这家」先选好的那家店（`propose_shop(merge)` 的 `into`）。第四轮 W3（审查清单 A4）写 → `MergePage` 读
    /// （经 `AssistantPagePrefill.takeMerge`，只认那一家源店的合并页、取一次即清）。原来合并页只会预选 App 自己推荐的那家，
    /// 去处条写「咖啡 → 订阅」、页上却是「咖啡 → 吃饭」，照着按「合并」就并错了。
    static var mergeInto: UUID?

    /// 加一条 / 改一条固定账单页预填（`propose_bill(add | edit)`）。只填给了的格。C3 写 → `BillPage` 读。
    static var bill: Bill?
    struct Bill: Hashable {
        var name: String?
        var amount: Double?
        var currency: String?
        var day: Int?
        var shopID: UUID?
        /// true = 自动打；false = 到日子先问我。
        var auto: Bool?
        var countsInPower: Bool?
        var note: String?
    }

    /// 欠条弹层 / 报销到账弹层预填的金额（`propose_iou`）。C3 写 → `IOUSheet` / `ClaimSheet` 读。
    static var iouAmount: Double?
    static var claimAmount: Double?

    /// 存 / 取弹层预填的金额（`propose_vault(save | withdraw)`）。C3 写 → `VaultSaveSheet` 读。
    static var vaultAmount: Double?

    /// 记一笔进账弹层预填（`propose_receipt` 带 `repeat_monthly`；第四轮 W11 · RULINGS H5-108 ①）。W11 写 → `IncomeAddSheet` 读
    /// （经 `AssistantPagePrefill.takeIncomeAdd`，取一次即清）。「每月 N 号重复」一进来就是开着的。
    static var incomeAdd: IncomeAdd?
    struct IncomeAdd: Hashable {
        var source: IncomeSource
        var amount: Double
        var from: String?
        var date: Date
        var repeatMonthly: Bool
    }

    /// 新目标弹层预填（`propose_vault(add_goal)`）。C3 写 → `NewGoalSheet` 读。
    static var goal: Goal?
    struct Goal: Hashable {
        var name: String?
        var target: Double?
        var currency: String?
        var deadline: Date?
        var autoSave: Double?
    }

    /// 保修弹层预填（`propose_warranty(add | edit)`）。C3 写 → `WarrantySheet` 读。
    static var warranty: Warranty?
    struct Warranty: Hashable {
        var name: String?
        var boughtOn: Date?
        var until: Date?
        var price: Double?
        var serial: String?
        var remind: Bool?
    }

    /// 全清（单测；会话重置）。
    static func reset() {
        ledgerOpenDay = nil
        trend = nil
        exportKind = nil
        billingDay = nil
        homeCurrency = nil
        newShop = nil
        renameShop = nil
        mergeInto = nil
        bill = nil
        iouAmount = nil
        claimAmount = nil
        vaultAmount = nil
        incomeAdd = nil
        goal = nil
        warranty = nil
    }
}
