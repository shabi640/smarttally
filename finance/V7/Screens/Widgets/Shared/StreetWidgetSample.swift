//
//  StreetWidgetSample.swift
//  v7 W · 手工构造的稿图快照：系统「添加小组件」画廊里的预览、placeholder、单测渲染、Xcode 预览共用
//
//  ⚠️ 同 StreetWidgetModel.swift：主 App 与小组件 target 都编它（只 import Foundation）。
//  数字全部来自稿图数据集（docs/v7/FIXTURE.md §1 / §5，E7 `StreetWidgetSnapshotTests` 从内存库算回来的同一组数）：
//    · `screen69`：2026-11-24（周二）09:41 · 今天 3 张 £49.50 · 3 章 · 没收摊；本月 £2,097.79 · 比上月同期 +£86；
//      规划派电力（02 变体 `seedPowerPlan`）剩 £318.20 / 1,200 · 还有 6 天 · 5 格；街上前 7 家（第 7 家是自己开的健身，FIXTURE §8-2）；
//      钱庄 进账 £3,404.20 · 欠我 £286（4 张，两个方向合计 5 张）· 我欠 £300 · 金库 £2,150 · 日本机票 £800 / 1,200 · 下次工资 12.20；
//      「记一笔」两家 = 本月次数最多的出行 15 次 · 吃饭 12 次（E7-NOTES ③-10）。
//    · `screen71`：同一天「记了星巴克 32 之后」（`seedAfterKeeperEntry`）：今天 4 张 £81.50 · 5 章；本月 £2,129.79 · +£118；
//      电力剩 £286.20 · 每天 £47.70；咖啡 £73.80 · 10 次 · 额度剩 £46.20；小票最近三张 楼下超市 · 地铁 · 街角咖啡 14:03（2026-12-16 起 App 里的店名换成普通词，稿图 71 里还是 Tesco · TfL · 星巴克，RULINGS 第 225 条）。
//  UUID 是写死的（小组件 target 里没有 MockupFixture.IDs）；只给预览和单测用，⛔ 别拿它们去查库。
//

import Foundation

enum StreetWidgetSample {

    /// 稿图那一天的某一刻（本地时区；StreetWidgetClock.calendar）。
    static func at(_ hour: Int, _ minute: Int, day: Int = 24) -> Date {
        var c = DateComponents()
        c.year = 2026; c.month = 11; c.day = day; c.hour = hour; c.minute = minute
        return StreetWidgetClock.calendar.date(from: c) ?? Date(timeIntervalSince1970: 0)
    }

    private static func uuid(_ n: Int) -> UUID {
        UUID(uuidString: String(format: "57000000-0000-4000-8000-%012d", n)) ?? UUID()
    }

    private typealias Shop = StreetWidgetSnapshot.ShopMini
    private typealias Receipt = StreetWidgetSnapshot.ReceiptMini

    // 街上的顺序（FIXTURE §3）：咖啡 · 日用 · 出行 · 吃饭 · 买买 · 玩乐 · 健身（前 7 家）
    private static func shops(after keeper: Bool) -> [Shop] {
        [
            Shop(id: uuid(1), name: "Coffee", nameZh: "咖啡", nameEn: "Coffee", iconName: "cup",
                 monthTotal: keeper ? 73.80 : 41.80, visits: keeper ? 10 : 9, lit: true, dim: false,
                 left: keeper ? 46.20 : 78.20, isFixed: false),
            Shop(id: uuid(2), name: "Grocery", nameZh: "日用", nameEn: "Grocery", iconName: "groceries",
                 monthTotal: 226, visits: 8, lit: true, dim: false, left: nil, isFixed: false),
            Shop(id: uuid(3), name: "Travel", nameZh: "出行", nameEn: "Travel", iconName: "transport",
                 monthTotal: 88, visits: 15, lit: true, dim: false, left: nil, isFixed: false),
            Shop(id: uuid(4), name: "Food", nameZh: "吃饭", nameEn: "Food", iconName: "dining",
                 monthTotal: 388, visits: 12, lit: false, dim: false, left: nil, isFixed: false),
            Shop(id: uuid(5), name: "Shopping", nameZh: "买买", nameEn: "Shopping", iconName: "shopping",
                 monthTotal: 138, visits: 3, lit: false, dim: false, left: 12, isFixed: false),
            Shop(id: uuid(6), name: "Fun", nameZh: "玩乐", nameEn: "Fun", iconName: "entertainment",
                 monthTotal: 0, visits: 0, lit: false, dim: true, left: nil, isFixed: false),
            Shop(id: uuid(7), name: "健身", nameZh: "健身", nameEn: "Gym", iconName: "gym",
                 monthTotal: 0, visits: 0, lit: false, dim: true, left: nil, isFixed: false),
        ]
    }

    private static func receipts(after keeper: Bool, english en: Bool) -> [Receipt] {
        let all = [
            Receipt(id: uuid(11), time: at(8, 12), merchant: en ? "Corner Café" : "街角咖啡", shop: "Coffee", shopZh: "咖啡", shopEn: "Coffee",
                    note: en ? "morning latte" : "早上的拿铁", amount: 4.60, currency: "GBP"),
            Receipt(id: uuid(12), time: at(12, 40), merchant: en ? "Corner Shop" : "楼下超市", shop: "Grocery", shopZh: "日用", shopEn: "Grocery",
                    note: en ? "milk and fruit" : "牛奶和水果", amount: 38.20, currency: "GBP"),
            Receipt(id: uuid(13), time: at(13, 30), merchant: en ? "Metro" : "地铁", shop: "Travel", shopZh: "出行", shopEn: "Travel",
                    note: en ? "tube" : "地铁", amount: 6.70, currency: "GBP"),
            Receipt(id: uuid(14), time: at(14, 3), merchant: en ? "Corner Café" : "街角咖啡", shop: "Coffee", shopZh: "咖啡", shopEn: "Coffee",
                    note: en ? "afternoon with colleagues" : "下午和同事", amount: 32.00, currency: "GBP"),
        ]
        return keeper ? Array(all.suffix(3)) : Array(all.prefix(3))
    }

    /// 69 / 70 屏那一刻（规划派：`withPower` 默认开；70 屏的大组件 / 钱庄不画电力，开着也一样）。
    static func screen69(lang: String = "zh-Hans", withPower: Bool = true) -> StreetWidgetSnapshot {
        make(lang: lang, afterKeeper: false, withPower: withPower)
    }

    /// 71 屏（锁屏 · 22:00）那一天：记了星巴克 32 之后；快照是 14:03 写的，画廊再把它推到 22:00。
    static func screen71(lang: String = "zh-Hans") -> StreetWidgetSnapshot {
        make(lang: lang, afterKeeper: true, withPower: true)
    }

    private static func make(lang: String, afterKeeper k: Bool, withPower: Bool) -> StreetWidgetSnapshot {
        let en = !lang.hasPrefix("zh")
        let shops = shops(after: k)
        let power = StreetWidgetSnapshot.Power(left: k ? 286.20 : 318.20, of: 1200, daysLeft: 6,
                                               perDay: k ? 47.70 : 53.03, segmentsOn: 5, state: "normal")
        var payday = DateComponents()
        payday.year = 2026; payday.month = 12; payday.day = 20
        return StreetWidgetSnapshot(
            version: StreetWidgetSnapshot.currentVersion,
            today: .init(total: k ? 81.50 : 49.50, count: k ? 4 : 3, stamps: k ? 5 : 3, closed: false, currency: "GBP",
                         dayLabel: "11.24 TUE", dayIndex: 24, dayKey: "2026-11-24"),
            month: .init(total: k ? 2129.79 : 2097.79, deltaVsLast: k ? 118 : 86, currency: "GBP", billingDay: 1),
            power: withPower ? power : nil,
            shops: shops,
            shopCount: 10,
            receipts: receipts(after: k, english: en),
            bank: .init(income: 3404.20, incomeSources: ["salary", "transfer", "interest"], owed: 286, iouCount: 5, owedCount: 4,
                        iOwe: 300, vault: 2150, goalName: en ? "Japan flights" : "日本机票", goalHave: 800, goalTarget: 1200,
                        nextPayday: StreetWidgetClock.calendar.date(from: payday), currency: "GBP"),
            frequentShops: [shops[2], shops[3]],
            totalStamps: k ? 1320 : 1318,
            isCloseTime: false,
            lang: en ? "en" : "zh-Hans",
            generatedAt: k ? at(14, 3) : at(9, 41))
    }
}
