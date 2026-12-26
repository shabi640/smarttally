//
//  StreetWidgetSnapshot.swift
//  finance · v7 小组件快照（P1-E7，契约 §5.7）
//
//  主 App 算好、小组件读的那一份数（69 / 70 / 71 屏上的每一个数都在这里）。
//  ⚠️ 这个文件**只 import Foundation**、⛔ 不引用 App 里的任何类型：总控会把它加进小组件 target 的同步组例外表
//     （IMPLEMENTATION-PLAN §7 第 1 条），小组件进程直接编它、用 `StreetWidgetSnapshot.read()` 读。
//  文件：App Group 容器根目录下的 `street-widget.json`（写入端 `StreetWidgetSnapshotWriter`，原子写）。
//  金额一律原始数（Double + 币种码），怎么印（£49.50 / £2,098）由小组件按契约 §6 的口径自己排；⛔ 没有百分比。
//
//  字段与稿图的对应（夹具数，FIXTURE §1 / §5）：
//  · today：69「今天」TODAY · 11.24 · £49.50 · 3 张 · 3 章 · 还没收摊；71 锁屏「£81.50 · 4 张 · 还没收摊」「5 章 · 今天」
//  · month：69「街」本月 £2,098 · 比上月同期 +£86
//  · power：69「街」底条 剩 £318 / 1,200 · 还有 6 天 · 每天 £53 · 节奏稳（设了电力才有）；71「电力剩 £286 · 还有 6 天」
//  · shops：69 / 70 的小招牌（≤ 7 家，街上的顺序；今天来过的亮、本月没来的虚线）
//  · receipts：70「今天的小票三行」（最近的三张，按时间先后）
//  · bank：70「钱庄」进账 · 本月 £3,404 / 欠我 £286 · 4 张欠条（owedCount）· 我欠 £300 / 金库 £2,150 · 机票 £800 / 1,200 /
//    下次工资 12.20；iouCount 是两个方向合计（16b「5 张欠条」，总控 11-09 拍板）
//  · frequentShops：69「记一笔」两家最常去的店（UI-SPEC §3.17：按本月次数）
//  · totalStamps：70 页眉 1,318 章；isCloseTime：70「22:00–24:00 能收摊」钮亮不亮
//

import Foundation

struct StreetWidgetSnapshot: Codable, Equatable {

    static let fileName = "street-widget.json"
    /// 与 `WidgetSnapshotStore.appGroupID`、两份 .entitlements 逐字相同（这里不引用它：这个文件要单独编进小组件）。
    static let appGroupID = "group.personal.finance"
    /// 小组件 kind 以后换 v7 的时候，写入端照样 `reloadAllTimelines`，这里不需要 kind。
    static let currentVersion = 1

    struct Today: Codable, Equatable {
        /// 今天店里的小票合计（主币种的街）。
        var total: Double
        var count: Int
        /// 今天的章（stamp + noteStamp）。
        var stamps: Int
        /// 今天（日历日）收摊了没（灯点亮不亮）。
        var closed: Bool
        var currency: String
        /// 「11.24 TUE」（中英同形：契约 §6「11.24 TUE · 第 24 天」/「11.24 TUE · Day 24」的前半）。
        var dayLabel: String
        /// 这一期的第几天（「第 24 天」/ "Day 24"）。
        var dayIndex: Int
        /// "2026-11-24"。
        var dayKey: String
    }

    struct Month: Codable, Equatable {
        /// 本期到现在店里的小票合计（主币种）。
        var total: Double
        /// 比上期同期多多少（负 = 少；上期一张都没有 = nil）。
        var deltaVsLast: Double?
        var currency: String
        /// 结账日（1 = 自然月：「比上月同期」；其余：「比上期同期」）。
        var billingDay: Int
    }

    struct Power: Codable, Equatable {
        var left: Double
        var of: Double
        var daysLeft: Int
        var perDay: Double
        /// 20 格里亮几格。
        var segmentsOn: Int
        /// "normal" | "low" | "out"（节奏稳 / 有点快 / 用完了）。
        var state: String
    }

    struct ShopMini: Codable, Equatable, Identifiable {
        /// 店的 id（深链 `paylog://shop/<id>`）。
        var id: UUID
        /// 库里的名字（默认店 = 英文规范名）。
        var name: String
        var nameZh: String
        var nameEn: String
        /// ST 图标目录里的名字。
        var iconName: String
        var monthTotal: Double
        var visits: Int
        /// 今天来过（亮灯）。
        var lit: Bool
        /// 本月还没来过（虚线）。
        var dim: Bool
        /// 定了额度：还剩多少。
        var left: Double?
        /// 有固定账单落在这家（「1,200 · 6 号 · 自动」那种招牌）。
        var isFixed: Bool
    }

    struct ReceiptMini: Codable, Equatable, Identifiable {
        var id: UUID
        var time: Date
        var merchant: String
        /// 店的库里名字 + 两种显示名（「咖啡 · 早上的拿铁」）。
        var shop: String
        var shopZh: String
        var shopEn: String
        var note: String?
        var amount: Double
        var currency: String
    }

    struct Bank: Codable, Equatable {
        /// 本期进账（正数）。
        var income: Double
        /// 本期进账的来源键，按金额从大到小（salary transfer interest sale otherIncome）。
        var incomeSources: [String]
        /// 别人欠我（逐张，钱庄页黑块同一个数；RULINGS H3-91）。
        var owed: Double
        /// 欠条张数，两个方向相加（16b 屏「5 张欠条」）。
        var iouCount: Int
        /// 别人欠我那一侧的欠条张数（70 屏「欠我 £286 · 4 张欠条」）。
        var owedCount: Int
        /// 我欠别人（逐张，不相抵）。
        var iOwe: Double
        /// 我欠别人那一侧的张数（不另存一格：iouCount 就是两侧相加，旧快照照样解得开）。
        var iOweCount: Int { max(0, iouCount - owedCount) }
        var vault: Double
        var goalName: String?
        var goalHave: Double?
        var goalTarget: Double?
        var nextPayday: Date?
        var currency: String
    }

    var version: Int
    var today: Today
    var month: Month
    var power: Power?
    /// ≤ 7 家（街上的顺序，关掉的店不在）。
    var shops: [ShopMini]
    /// 街上一共几家店（「今天来过的亮灯 · N 家」）。
    var shopCount: Int
    /// 今天最近的 ≤ 3 张（按时间先后）。
    var receipts: [ReceiptMini]
    var bank: Bank
    /// 两家最常去的店（本月次数）。
    var frequentShops: [ShopMini]
    var totalStamps: Int
    /// 收摊钮亮不亮：22:00–24:00。
    var isCloseTime: Bool
    /// "zh-Hans" | "en"。
    var lang: String
    var generatedAt: Date

    // MARK: - 读写

    /// App Group 容器里那个文件；拿不到容器（未签名构建）就退到本进程的 Application Support。
    static func defaultURL() -> URL? {
        if let group = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) {
            return group.appendingPathComponent(fileName)
        }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent(fileName)
    }

    static func makeEncoder() -> JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        return e
    }

    /// 读（小组件用）。没有文件 / 解不开 = nil（小组件画占位）。
    static func read(from url: URL? = nil) -> StreetWidgetSnapshot? {
        guard let url = url ?? defaultURL(), let data = try? Data(contentsOf: url) else { return nil }
        return decode(data)
    }

    static func decode(_ data: Data) -> StreetWidgetSnapshot? {
        try? JSONDecoder().decode(StreetWidgetSnapshot.self, from: data)
    }

    func encoded() throws -> Data { try Self.makeEncoder().encode(self) }

    /// 原子写（写一半的文件小组件读不到）。
    func write(to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try encoded().write(to: url, options: [.atomic])
    }
}
