//
//  KeeperCardData.swift
//  finance · v7 AI 接口批 · 地基（契约 docs/v7/ai/AI-CONTRACTS.md §2.6；归属：总控。算数的函数在 KeeperCardDataBuilder.swift，归 A2）
//
//  月结单卡 / 趋势卡 / 某一天的卡上的数。规格的要求是「卡上的数就是对应接口返回给模型的那一份」（§4.1 第 4 条），
//  所以这三份数据只有一个出处：`KeeperCardDataBuilder`（A2 实现）—— 卡片视图（A2）画它，展示出口（B1）把它
//  编成返回给模型的 JSON。两边都不许另算一遍。
//
//  ⛔ 展示不写库（规格 §4.1）：这里只许调只读的引擎函数（`StatementEngine.statement` / `preview` / `lines`、
//  `TrendData.*`、`DayCloseEngine.daySummary` / `status`、`RouteEngine.summary`），别调 `generateIfDue`、收摊、补打账单。
//

import Foundation
import SwiftData

/// 月结单卡（81）/ `show_statement` 的返回。
struct KeeperStatementCardData: Hashable, Sendable {
    /// 月结单上的一行（按店；固定的两家照月结单页并成一行「房子 · 订阅」）。
    struct Line: Hashable, Sendable {
        /// 店名（显示名，按当前语言）。
        var name: String
        /// 名字后面的小字（「最常去 Nando's」「固定 · 不算电力」）；没有 = nil。
        var sub: String?
        var total: Double
        var count: Int
    }
    enum Flag: String, Hashable, Sendable {
        /// 收满了（每天都收了摊）。
        case full
        /// 守住了电力。
        case held
        /// 存到了一个金库目标。
        case saved
    }

    /// 账期键（`2026-10` 或 `2026-10-20`）。
    var periodKey: String
    /// 这一期的第一天 / 最后一天（本地日历日，两头都含）。
    var from: String
    var to: String
    /// false = 本期进行中的活月结单（现算的，不是库里打出来的那张）。
    var isFinal: Bool
    var currency: String
    var total: Double
    var count: Int
    /// 花得最多的几家，最多 3 行。
    var lines: [Line]
    /// 一共几家店有小票（卡底「只印前 3 家」用）。
    var shopCount: Int
    /// 比上一期（整期对整期）；没有上一期 = nil。
    var vsPrevious: Double?
    /// 电力还剩多少；没设电力 = nil。
    var powerLeft: Double?
    /// 收摊天数 / 这一期的天数（「29/31」）。
    var closedDays: Int
    var days: Int
    var flags: Set<Flag>
}

/// 趋势卡（82）/ `show_trend` 的返回。
struct KeeperTrendCardData: Hashable, Sendable {
    struct Point: Hashable, Sendable {
        /// 账期键。
        var key: String
        var total: Double
        /// 这一期还没过完（柱子画荧光黄斜纹）。
        var isCurrent: Bool
    }
    struct Top: Hashable, Sendable {
        /// 店名（显示名）。
        var name: String
        var total: Double
    }

    var currency: String
    /// 近 12 期，旧的在前。
    var points: [Point]
    /// 花得最多的几家，最多 3 行。只给钱数，⛔ 不给百分比。
    var top: [Top]
    var share: TrendShareMode
    var excludeFixed: Bool
}

/// 某一天的卡（83）/ `show_day` 与 `get_day` 的返回。
struct KeeperDayCardData: Hashable, Sendable {
    enum Status: String, Hashable, Sendable {
        case closed, unclosed, unlogged, future
    }

    /// 那一天（本地日历日 `YYYY-MM-DD`）。
    var dayKey: String
    var status: Status
    var count: Int
    var totals: [AssistantMoneyTotal]
    /// 那天的小票，按时间从早到晚（稿图 83 与账本展开那一天都是这个顺序；总控 11-11 订正，原注释写反了），最多 20 张。
    var receiptIDs: [UUID]
    /// 去了哪几家店（显示名，按小票的先后，去重）。
    var shops: [String]
    /// 那天攒了几个章。
    var stamps: Int
    /// 补收的摊。
    var lateClose: Bool
    /// 路线：站数 / 公里数 / 线上张数。大多数小票没有位置，没有就是 nil，⛔ 不编。
    var routeStops: Int?
    var routeKm: Double?
    var routeOnline: Int?
}
