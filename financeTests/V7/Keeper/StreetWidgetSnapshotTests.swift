//
//  StreetWidgetSnapshotTests.swift
//  financeTests · v7 小组件快照（P1-E7）
//
//  快照从稿图数据集算出 69 / 70 / 71 屏的数（FIXTURE §1 / §5）：
//  今天 £49.50 · 3 张 · 3 章 · 还没收摊；本月 £2,098（£2,097.79）· 比上月同期 +£86；
//  钱庄 进账 £3,404.20 · 欠我 £286（4 张；两个方向合计 5 张）· 我欠 £300 · 金库 £2,150（机票 £800 / 1,200）· 下次工资 12.20；
//  电力（02 变体）剩 £318 / 1,200 · 还有 6 天 · 每天 £53 · 5 格；记了星巴克之后（71 锁屏）£81.50 · 4 张 · 5 章 · 电力剩 £286。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial)
@MainActor
struct StreetWidgetSnapshotTests {

    private func world(lang: String = "zh-Hans") throws -> (ModelContainer, ModelContext) {
        MockupFixture.apply(settings: ())
        let container = try SharedModelContainer.makeInMemoryContainer()
        let context = ModelContext(container)
        try MockupFixture.seed(into: context, lang: lang)
        return (container, context)
    }

    private func snap(_ context: ModelContext, lang: String = "zh-Hans") -> StreetWidgetSnapshot {
        StreetWidgetSnapshotWriter.snapshot(context: context, now: MockupFixture.now, lang: lang, home: "GBP", billingDay: 1)
    }

    private func cents(_ v: Double?) -> Int? { v.map { Int(($0 * 100).rounded()) } }

    @Test func todayAndMonthMatchScreen69() throws {
        let (_, ctx) = try world()
        let s = snap(ctx)
        #expect(cents(s.today.total) == 4950)
        #expect(s.today.count == 3)
        #expect(s.today.stamps == 3)
        #expect(s.today.closed == false)
        #expect(s.today.currency == "GBP")
        #expect(s.today.dayLabel == "11.24 TUE")
        #expect(s.today.dayIndex == 24)
        #expect(s.today.dayKey == "2026-11-24")
        #expect(cents(s.month.total) == 209_779)
        #expect(cents(s.month.deltaVsLast) == 8_600)
        #expect(s.power == nil)
        #expect(s.isCloseTime == false)
        #expect(s.totalStamps == 1_318)
        #expect(s.lang == "zh-Hans")
    }

    @Test func shopsMatchTheStreet() throws {
        let (_, ctx) = try world()
        let s = snap(ctx)
        // 街上的顺序（FIXTURE §3）：咖啡 · 日用 · 出行 · 吃饭 · 买买 · 玩乐 · 健身 · 房子 · 订阅 · 其他；关掉的宠物不在。
        #expect(s.shops.map(\.name) == ["Coffee", "Grocery", "Travel", "Food", "Shopping", "Fun", "健身"])
        #expect(s.shopCount == 10)
        let byName = Dictionary(uniqueKeysWithValues: s.shops.map { ($0.name, $0) })
        #expect(cents(byName["Coffee"]?.monthTotal) == 4_180)
        #expect(byName["Coffee"]?.visits == 9)
        #expect(byName["Coffee"]?.lit == true)
        #expect(cents(byName["Coffee"]?.left) == 7_820)
        #expect(cents(byName["Grocery"]?.monthTotal) == 22_600)
        #expect(byName["Grocery"]?.visits == 8)
        #expect(byName["Travel"]?.visits == 15)
        #expect(cents(byName["Travel"]?.monthTotal) == 8_800)
        #expect(cents(byName["Food"]?.monthTotal) == 38_800)
        #expect(byName["Food"]?.visits == 12)
        #expect(byName["Food"]?.lit == false)
        #expect(cents(byName["Shopping"]?.monthTotal) == 13_800)
        #expect(byName["Shopping"]?.visits == 3)
        #expect(cents(byName["Shopping"]?.left) == 1_200)
        #expect(byName["Fun"]?.dim == true)
        #expect(byName["Coffee"]?.nameZh == "咖啡")
        #expect(byName["Coffee"]?.nameEn == "Coffee")
        #expect(byName["Coffee"]?.iconName == "cup")
        // 「记一笔」两家最常去的店（本月次数）：出行 15 次、吃饭 12 次。
        #expect(s.frequentShops.map(\.name) == ["Travel", "Food"])
    }

    @Test func receiptsAreTodaysLatestThree() throws {
        let (_, ctx) = try world()
        let s = snap(ctx)
        #expect(s.receipts.map(\.merchant) == ["星巴克", "Tesco", "TfL"])
        #expect(s.receipts.map { Int(($0.amount * 100).rounded()) } == [460, 3_820, 670])
        #expect(s.receipts.first?.note == "早上的拿铁")
        #expect(s.receipts.first?.shopZh == "咖啡")
        #expect(s.receipts.first?.id == MockupFixture.IDs.todayStarbucks)
    }

    /// 系统「添加小组件」画廊里的预览（`StreetWidgetSample`，2026-12-16 起店名是普通词，RULINGS 第 225 条）和夹具快照**按位置对**：
    /// 金额、币种、店（分类）、备注逐张一样；店名不比（夹具里是稿图的真店名，预览里是「街角咖啡 · 楼下超市 · 地铁」）。
    @Test func sampleReceiptsLineUpWithTheFixtureByPosition() throws {
        for lang in ["zh-Hans", "en"] {
            let (_, ctx) = try world(lang: lang)
            let fixture = snap(ctx, lang: lang).receipts
            let sample = StreetWidgetSample.screen69(lang: lang).receipts
            #expect(sample.count == fixture.count, "\(lang)")
            for (i, pair) in zip(sample, fixture).enumerated() {
                #expect(cents(pair.0.amount) == cents(pair.1.amount), "\(lang) #\(i) 金额")
                #expect(pair.0.currency == pair.1.currency, "\(lang) #\(i) 币种")
                #expect(pair.0.shopZh == pair.1.shopZh && pair.0.shopEn == pair.1.shopEn, "\(lang) #\(i) 店")
                #expect(pair.0.note == pair.1.note, "\(lang) #\(i) 备注")
            }
        }
        // 记了一笔之后（71 屏）：最近三张是后三张。
        let (_, ctx) = try world()
        try MockupFixture.seedPowerPlan(context: ctx)
        try MockupFixture.seedAfterKeeperEntry(context: ctx, lang: "zh-Hans")
        let after = snap(ctx).receipts
        let sample71 = StreetWidgetSample.screen71().receipts
        #expect(sample71.count == after.count)
        for (i, pair) in zip(sample71, after).enumerated() {
            #expect(cents(pair.0.amount) == cents(pair.1.amount), "71 #\(i) 金额")
            #expect(pair.0.shopZh == pair.1.shopZh, "71 #\(i) 店")
        }
    }

    /// 预览里的店名（文144）：逐字，中英。
    @Test func sampleMerchantsAreOrdinaryWords() {
        #expect(StreetWidgetSample.screen69().receipts.map(\.merchant) == ["街角咖啡", "楼下超市", "地铁"])
        #expect(StreetWidgetSample.screen69(lang: "en").receipts.map(\.merchant) == ["Corner Café", "Corner Shop", "Metro"])
        #expect(StreetWidgetSample.screen71().receipts.map(\.merchant) == ["楼下超市", "地铁", "街角咖啡"])
        #expect(StreetWidgetSample.screen71(lang: "en").receipts.map(\.merchant) == ["Corner Shop", "Metro", "Corner Café"])
    }

    @Test func bankMatchesScreen70() throws {
        let (_, ctx) = try world()
        let b = snap(ctx).bank
        #expect(cents(b.income) == 340_420)
        #expect(b.incomeSources == ["salary", "transfer", "interest"])
        #expect(cents(b.owed) == 28_600)
        #expect(b.owedCount == 4)
        #expect(b.iouCount == 5)   // 两个方向合计（16b「5 张欠条」，总控 11-09 拍板）
        #expect(cents(b.iOwe) == 30_000)
        #expect(cents(b.vault) == 215_000)
        #expect(b.goalName == "日本机票")
        #expect(cents(b.goalHave) == 80_000)
        #expect(cents(b.goalTarget) == 120_000)
        #expect(b.nextPayday.map { StreetClock.dayKey($0) } == "2026-12-20")
    }

    @Test func powerVariantMatchesScreen69() throws {
        let (_, ctx) = try world()
        try MockupFixture.seedPowerPlan(context: ctx)
        let p = snap(ctx).power
        #expect(cents(p?.left) == 31_820)
        #expect(p?.of == 1_200)
        #expect(p?.daysLeft == 6)
        #expect(p.map { Int($0.perDay.rounded()) } == 53)
        #expect(p?.segmentsOn == 5)
        #expect(p?.state == "normal")
    }

    @Test func afterKeeperEntryMatchesLockScreen71() throws {
        let (_, ctx) = try world()
        try MockupFixture.seedPowerPlan(context: ctx)
        try MockupFixture.seedAfterKeeperEntry(context: ctx, lang: "zh-Hans")
        let s = snap(ctx)
        #expect(cents(s.today.total) == 8_150)
        #expect(s.today.count == 4)
        #expect(s.today.stamps == 5)
        #expect(cents(s.power?.left) == 28_620)
        #expect(s.power?.segmentsOn == 5)
        // 最近三张：Tesco · TfL · 星巴克 14:03。
        #expect(s.receipts.map(\.merchant) == ["Tesco", "TfL", "星巴克"])
    }

    @Test func englishNamesAndRoundTrip() throws {
        let (_, ctx) = try world(lang: "en")
        let s = snap(ctx, lang: "en")
        #expect(s.lang == "en")
        #expect(s.bank.goalName == "Japan flights")
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("keeper-snap-\(UUID().uuidString)")
        let url = dir.appendingPathComponent(StreetWidgetSnapshot.fileName)
        try s.write(to: url)
        let back = StreetWidgetSnapshot.read(from: url)
        #expect(back == s)
        try? FileManager.default.removeItem(at: dir)
        #expect(StreetWidgetSnapshot.read(from: dir.appendingPathComponent("missing.json")) == nil)
    }
}
