//
//  WidgetWideNumbersTests.swift
//  financeTests · 位数多的钱（宽三）：把真小组件视图（主 App 和小组件 target 共用的 Shared/ 那一套）按四种尺寸
//  （小 158×158 · 中 338×158 · 大 338×354 · 锁屏长条 170×64）× 四套钱（KRW / VND / JPY / 带零头的英镑）× 中英渲成 PNG，
//  写到 /tmp/v7-k3/wide/<套>-<名字>-<zh|en>.png（拿去人眼看有没有被切 / 被盖）；断言只管「渲得出来、尺寸对」，
//  外加几条纯函数：去符号、电力条往下退的几档里前两档就是原来的两档。
//

import Testing
import Foundation
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite(.v7Serial)
struct WidgetWideNumbersTests {
    static let outDir = URL(fileURLWithPath: "/tmp/v7-k3/wide")

    /// 四套（同 `-STLongSum`：KRW ×2,000 到 100 · VND ×35,000 到 1,000 · JPY ×200 到 10 · GBPP ×1.37 留两位）。
    struct CurrencySet { let name: String; let code: String; let factor: Double; let step: Double }
    static let sets = [CurrencySet(name: "KRW", code: "KRW", factor: 2000, step: 100), CurrencySet(name: "VND", code: "VND", factor: 35000, step: 1000),
                       CurrencySet(name: "JPY", code: "JPY", factor: 200, step: 10), CurrencySet(name: "GBPP", code: "GBP", factor: 1.37, step: 0.01)]

    static func scaled(_ s: StreetWidgetSnapshot, _ set: CurrencySet) -> StreetWidgetSnapshot {
        func f(_ v: Double) -> Double { (v * set.factor / set.step).rounded() * set.step }
        var o = s
        o.today.total = f(o.today.total); o.today.currency = set.code
        o.month.total = f(o.month.total); o.month.deltaVsLast = o.month.deltaVsLast.map(f); o.month.currency = set.code
        if var p = o.power { p.left = f(p.left); p.of = f(p.of); p.perDay = f(p.perDay); o.power = p }
        func shop(_ m: StreetWidgetSnapshot.ShopMini) -> StreetWidgetSnapshot.ShopMini {
            var m = m; m.monthTotal = f(m.monthTotal); m.left = m.left.map(f); return m
        }
        o.shops = o.shops.map(shop); o.frequentShops = o.frequentShops.map(shop)
        o.receipts = o.receipts.map { var r = $0; r.amount = f(r.amount); r.currency = set.code; return r }
        o.bank.income = f(o.bank.income); o.bank.owed = f(o.bank.owed); o.bank.iOwe = f(o.bank.iOwe); o.bank.vault = f(o.bank.vault)
        o.bank.goalHave = o.bank.goalHave.map(f); o.bank.goalTarget = o.bank.goalTarget.map(f); o.bank.currency = set.code
        return o
    }

    private func render<V: View>(_ view: V, size: CGSize, name: String) -> CGSize? {
        let r = ImageRenderer(content: view.frame(width: size.width, height: size.height).environment(\.colorScheme, .dark))
        r.scale = 2
        guard let img = r.uiImage, let data = img.pngData() else { return nil }
        try? data.write(to: Self.outDir.appendingPathComponent(name + ".png"))
        return img.size
    }

    private func widget<V: View>(_ v: V, _ size: CGSize) -> some View {
        v.frame(width: size.width, height: size.height)
            .background(WG.bg)
            .clipShape(RoundedRectangle(cornerRadius: WG.corner, style: .continuous))
            .padding(12)
            .background(ST.Color.hex(0x1C1C22))
    }

    @Test func renderRealWidgetsWithLongNumbers() throws {
        try FileManager.default.createDirectory(at: Self.outDir, withIntermediateDirectories: true)
        let cal = StreetWidgetClock.calendar
        var failed: [String] = []
        for lang in ["zh-Hans", "en"] {
            let tag = lang.hasPrefix("zh") ? "zh" : "en"
            for set in Self.sets {
                let s69 = StreetWidgetTimeline.project(Self.scaled(StreetWidgetSample.screen69(lang: lang), set), to: StreetWidgetSample.at(9, 41), calendar: cal)
                let s71 = StreetWidgetTimeline.project(Self.scaled(StreetWidgetSample.screen71(lang: lang), set), to: StreetWidgetSample.at(22, 0), calendar: cal)
                let homes: [(String, AnyView, CGSize)] = [
                    ("小-今天", AnyView(TodayWidgetView(snap: s69)), WG.small),
                    ("小-本月已花", AnyView(MonthWidgetView(snap: s69)), WG.small),
                    ("中-街", AnyView(StreetWidgetView(snap: s69)), WG.medium),
                    ("中-钱庄", AnyView(BankWidgetView(snap: s69, calendar: cal)), WG.medium),
                    ("中-本月已花", AnyView(MonthMediumWidgetView(snap: s69)), WG.medium),
                    ("大-街和小票", AnyView(StreetReceiptsWidgetView(snap: s71, calendar: cal)), WG.large),
                ]
                for (name, v, size) in homes {
                    if render(widget(v, size), size: CGSize(width: size.width + 24, height: size.height + 24), name: "\(set.name)-\(name)-\(tag)") == nil {
                        failed.append("\(set.name)-\(name)-\(tag)")
                    }
                }
                let lock = LockRectView(snap: s71)
                let cell = lock.frame(width: WG.rect.width, height: WG.rect.height)
                    .background(Color.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .padding(12).background(ST.Color.hex(0x1C1C22))
                if render(cell, size: CGSize(width: WG.rect.width + 24, height: WG.rect.height + 24), name: "\(set.name)-锁屏长条-\(tag)") == nil {
                    failed.append("\(set.name)-锁屏长条-\(tag)")
                }
            }
        }
        #expect(failed.isEmpty, "没渲出来：\(failed.joined(separator: "、"))")
    }

    /// 宽四：真机上小组件的最小 / 最大尺寸（小 148 / 170 方、中 321×148 / 364×170、大 321×324 / 364×382）× 四套 × 中英；
    /// 写到 /tmp/v7-k3/wide-real/<套>-<名字>-<宽x高>-<zh|en>.png。
    @Test func renderRealWidgetsAtTheSmallestAndLargestSizes() throws {
        let dir = URL(fileURLWithPath: "/tmp/v7-k3/wide-real")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let cal = StreetWidgetClock.calendar
        let sizes: [(String, CGSize)] = [("小", CGSize(width: 148, height: 148)), ("小", CGSize(width: 170, height: 170)),
                                         ("中", CGSize(width: 321, height: 148)), ("中", CGSize(width: 364, height: 170)),
                                         ("大", CGSize(width: 321, height: 324)), ("大", CGSize(width: 364, height: 382))]
        var failed: [String] = []
        for lang in ["zh-Hans", "en"] {
            let tag = lang.hasPrefix("zh") ? "zh" : "en"
            for set in Self.sets {
                let s69 = StreetWidgetTimeline.project(Self.scaled(StreetWidgetSample.screen69(lang: lang), set), to: StreetWidgetSample.at(9, 41), calendar: cal)
                let s71 = StreetWidgetTimeline.project(Self.scaled(StreetWidgetSample.screen71(lang: lang), set), to: StreetWidgetSample.at(22, 0), calendar: cal)
                for (family, size) in sizes {
                    let views: [(String, AnyView)]
                    switch family {
                    case "小": views = [("今天", AnyView(TodayWidgetView(snap: s69))), ("本月已花", AnyView(MonthWidgetView(snap: s69)))]
                    case "中": views = [("街", AnyView(StreetWidgetView(snap: s69))), ("钱庄", AnyView(BankWidgetView(snap: s69, calendar: cal))),
                                        ("本月已花", AnyView(MonthMediumWidgetView(snap: s69)))]
                    default: views = [("街和小票", AnyView(StreetReceiptsWidgetView(snap: s71, calendar: cal)))]
                    }
                    for (name, v) in views {
                        let n = "\(set.name)-\(family)-\(name)-\(Int(size.width))x\(Int(size.height))-\(tag)"
                        let r = ImageRenderer(content: widget(v, size).environment(\.colorScheme, .dark))
                        r.scale = 2
                        guard let data = r.uiImage?.pngData() else { failed.append(n); continue }
                        try data.write(to: dir.appendingPathComponent(n + ".png"))
                    }
                }
            }
        }
        #expect(failed.isEmpty, "没渲出来：\(failed.joined(separator: "、"))")
    }

    /// 收尾·小组件：改前改后比图用 —— 五套（GBP 原样英镑 · KRW · VND · JPY · GBPP 带零头的英镑）× 小 148 / 158 / 170、中 321×148 / 338×158 / 364×170、
    /// 大 321×324 / 338×354 / 364×382 × 中英，写到 /tmp/v7-k3/close-out/<套>-<家族>-<名字>-<宽x高>-<zh|en>.png。
    @Test func renderEverySizeForTheClosingRound() throws {
        let dir = URL(fileURLWithPath: "/tmp/v7-k3/close-out")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let cal = StreetWidgetClock.calendar
        let sizes: [(String, [CGSize])] = [
            ("小", [CGSize(width: 148, height: 148), CGSize(width: 158, height: 158), CGSize(width: 170, height: 170)]),
            ("中", [CGSize(width: 321, height: 148), CGSize(width: 338, height: 158), CGSize(width: 364, height: 170)]),
            ("大", [CGSize(width: 321, height: 324), CGSize(width: 338, height: 354), CGSize(width: 364, height: 382)])]
        var failed: [String] = []
        for lang in ["zh-Hans", "en"] {
            let tag = lang.hasPrefix("zh") ? "zh" : "en"
            for setName in ["GBP", "KRW", "VND", "JPY", "GBPP"] {
                func prep(_ s: StreetWidgetSnapshot) -> StreetWidgetSnapshot {
                    setName == "GBP" ? s : Self.scaled(s, Self.sets.first { $0.name == setName }!)
                }
                let s69 = StreetWidgetTimeline.project(prep(StreetWidgetSample.screen69(lang: lang)), to: StreetWidgetSample.at(9, 41), calendar: cal)
                let s71 = StreetWidgetTimeline.project(prep(StreetWidgetSample.screen71(lang: lang)), to: StreetWidgetSample.at(22, 0), calendar: cal)
                for (family, list) in sizes {
                    let views: [(String, AnyView)]
                    switch family {
                    case "小": views = [("今天", AnyView(TodayWidgetView(snap: s69))), ("本月已花", AnyView(MonthWidgetView(snap: s69)))]
                    case "中": views = [("街", AnyView(StreetWidgetView(snap: s69))), ("钱庄", AnyView(BankWidgetView(snap: s69, calendar: cal))),
                                        ("本月已花", AnyView(MonthMediumWidgetView(snap: s69)))]
                    default: views = [("街和小票", AnyView(StreetReceiptsWidgetView(snap: s71, calendar: cal)))]
                    }
                    for size in list {
                        for (name, v) in views {
                            let n = "\(setName)-\(family)-\(name)-\(Int(size.width))x\(Int(size.height))-\(tag)"
                            let r = ImageRenderer(content: widget(v, size).environment(\.colorScheme, .dark))
                            r.scale = 2
                            guard let data = r.uiImage?.pngData() else { failed.append(n); continue }
                            try data.write(to: dir.appendingPathComponent(n + ".png"))
                        }
                    }
                }
            }
        }
        #expect(failed.isEmpty, "没渲出来：\(failed.joined(separator: "、"))")
    }

    // MARK: 收尾 · 题 596 D：店牌短数

    /// 中文：不小于 100万写整数万；1万到 100万留一位小数（去掉 .0）；不到 1万写全数。
    @Test func shortNumberChinese() {
        func zh(_ v: Double) -> String { WGShortNumber.text(v, english: false) }
        #expect(zh(13_580_000) == "1358万")
        #expect(zh(119_147_000) == "11915万", "九位数照整数万写")
        #expect(zh(1_000_000) == "100万", "整 100万 = 分界，写整数万")
        #expect(zh(999_960) == "100万", "四舍五入进到 100万：不写「100.0万」")
        #expect(zh(999_500) == "100万")
        #expect(zh(999_400) == "99.9万", "一位小数")
        #expect(zh(1_234_500) == "123万")
        #expect(zh(1_235_000) == "124万", "整数万四舍五入")
        #expect(zh(84_000) == "8.4万")
        #expect(zh(80_000) == "8万", "末尾 .0 去掉")
        #expect(zh(99_950) == "10万")
        #expect(zh(10_000) == "1万", "1万 = 分界")
        #expect(zh(9_999) == "9,999", "不到 1万照旧写全")
        #expect(zh(9_999.6) == "1万", "先取整再判分界")
        #expect(zh(388) == "388")
        #expect(zh(0) == "0")
        #expect(zh(-84_000) == "−8.4万", "负数留负号")
        #expect(zh(-9_000) == "−9,000")
        #expect(zh(-0.2) == "0", "取整成 0 不带负号")
    }

    /// 英文：K / M / B、三位有效数字、四舍五入、去掉末尾 0。
    @Test func shortNumberEnglish() {
        func en(_ v: Double) -> String { WGShortNumber.text(v, english: true) }
        #expect(en(1_464_000) == "1.46M")
        #expect(en(13_580_000) == "13.6M")
        #expect(en(119_147_000) == "119M")
        #expect(en(452_000) == "452K")
        #expect(en(1_500) == "1.5K")
        #expect(en(1_000) == "1K", "1,000 = 分界")
        #expect(en(999) == "999", "不到 1,000 写全")
        #expect(en(999_600) == "1M", "进位：不写「1000K」")
        #expect(en(9_996) == "10K", "进位后仍是三位有效数字")
        #expect(en(99_960) == "100K")
        #expect(en(1_000_000_000) == "1B")
        #expect(en(12_345_678_901) == "12.3B")
        #expect(en(0) == "0")
        #expect(en(-1_464_000) == "−1.46M", "负数留负号")
        #expect(en(-300) == "−300")
    }

    private func shop(_ i: Int, _ total: Double, fixed: Bool = false) -> StreetWidgetSnapshot.ShopMini {
        StreetWidgetSnapshot.ShopMini(id: UUID(uuidString: String(format: "58000000-0000-4000-8000-%012d", i))!, name: "S\(i)", nameZh: "店\(i)", nameEn: "S\(i)",
                                      iconName: "cup", monthTotal: total, visits: 1, lit: false, dim: false, left: nil, isFixed: fixed)
    }

    /// 整排一起换：只要有一块 7 号写全数放不下，五块一起换短数；全放得下一个都不换；短数整排放不下 7 号 = 裁（要回报）。
    @Test func shopRowSwitchesAsAWholeRow() {
        let medium: CGFloat = 338 - 26 - 118 - 14     // 中号右栏的宽
        let small = [shop(1, 73.8), shop(2, 226), shop(3, 88), shop(4, 388), shop(5, 138)]
        #expect(WGShopRow.plan(shops: small, currency: "GBP", english: true, rowWidth: medium) == .full, "英镑那套：一个都不换")
        let oneBig = [shop(1, 88), shop(2, 226), shop(3, 13_580_000), shop(4, 388), shop(5, 138)]
        for en in [false, true] {
            let p = WGShopRow.plan(shops: oneBig, currency: "VND", english: en, rowWidth: medium)
            #expect(p != .full, "一块放不下 → 整排换（\(en ? "en" : "zh")）")
            if case .short(let size) = p { #expect(size >= 7, "不走 6 号") } else { Issue.record("一块 13,580,000 在中号右栏短数 7 号也该放得下，实际 \(p)") }
        }
        // 同一排的字号只有一个：短数的字号是整排共用的 Plan 值；选的是「最宽那块放得下的最大号」
        let shortW = WGShopRow.shortNeed(oneBig, english: false, size: 10)
        #expect(shortW == WGShopRow.shortNeed([oneBig[2]], english: false, size: 10), "最宽的一块定整排的宽")
        // 九位数：照整数万写，宽到 7 号也放不下时是 .clipped（交回所有者），不是 6 号
        // （招牌不能比图标窄：招牌宽按不小于 28 算，所以要写得足够长才到 7 号也放不下）
        let huge = [shop(1, 13_580_000_000), shop(2, 1), shop(3, 1), shop(4, 1), shop(5, 1)]
        #expect(WGShopRow.plan(shops: huge, currency: "VND", english: false, rowWidth: 60) == .clipped)
        // 固定账单那家（不带币种的数）同样跟着换
        #expect(WGShopRow.plan(shops: [shop(1, 13_580_000, fixed: true)] + small, currency: "GBP", english: true, rowWidth: 130) != .full)
    }

    /// 四套真数在中号 / 大号里的 Plan（所有者批的规矩：不进 6 号；英镑、日元那套放得下的写全数）。
    @Test func shopRowPlanForTheFourSets() {
        let cal = StreetWidgetClock.calendar
        let rows: [(String, CGFloat, Int)] = [("中号 338", 338 - 26 - 118 - 14, 5), ("中号 364", 364 - 26 - 118 - 14, 5), ("大号 338", 338 - 26, 7), ("大号 321", 321 - 26, 7)]
        for en in [false, true] {
            let lang = en ? "en" : "zh-Hans"
            let base = StreetWidgetTimeline.project(StreetWidgetSample.screen71(lang: lang), to: StreetWidgetSample.at(22, 0), calendar: cal)
            for (label, width, count) in rows {
                #expect(WGShopRow.plan(shops: Array(base.shops.prefix(count)), currency: "GBP", english: en, rowWidth: width) == .full, "英镑 \(label)")
                for set in Self.sets {
                    let snap = StreetWidgetTimeline.project(Self.scaled(StreetWidgetSample.screen71(lang: lang), set), to: StreetWidgetSample.at(22, 0), calendar: cal)
                    let p = WGShopRow.plan(shops: Array(snap.shops.prefix(count)), currency: set.code, english: en, rowWidth: width)
                    #expect(p != .clipped, "\(set.name) \(label) \(en ? "en" : "zh")：短数 7 号也放不下")
                }
            }
        }
    }


    /// 题 603：短数不碰框。越南盾 / 韩元中号「街」的整排字号（中文 / 英文）；老规矩选 8.5 且不碰框的排（越南盾 321 英文）仍是 8.5，一个像素不变。
    /// 老规矩（10 / 8.5 / 7）选中的那一档碰框，才用细档（9.5 / 9 / 8 / 7.5）；短数里不带空（「万」前面没有空格）。
    @Test func shortNumbersStayOffTheBorderWithOneSizePerRow() {
        let cal = StreetWidgetClock.calendar
        func plan(_ name: String, _ en: Bool, _ width: CGFloat) -> WGShopRow.Plan {
            let set = Self.sets.first { $0.name == name }!
            let lang = en ? "en" : "zh-Hans"
            let snap = StreetWidgetTimeline.project(Self.scaled(StreetWidgetSample.screen71(lang: lang), set), to: StreetWidgetSample.at(22, 0), calendar: cal)
            return WGShopRow.plan(shops: Array(snap.shops.prefix(5)), currency: set.code, english: en, rowWidth: width - 26 - 118 - 14)
        }
        // 四排各自的字号（中文）：老规矩 321 → 8.5、338 → 10，碰框，所以往下找小半号
        #expect(plan("VND", false, 338) == .short(9), "越南盾 338 中文：10 号「1358万」碰框 → 9 号")
        #expect(plan("VND", false, 321) == .short(7.5), "越南盾 321 中文：8.5 号碰框，8 号按 1.0 不够 → 7.5 号")
        #expect(plan("KRW", false, 338) == .short(9), "韩元 338 中文：10 号「45.2万」碰框，9.5 号按 1.0 不够 → 9 号")
        #expect(plan("KRW", false, 321) == .short(8), "韩元 321 中文：8.5 号碰框 → 8 号")
        // 不碰框的排一个像素不变：364 宽越南盾 10 号；英文 321 宽 8.5 号（细档不许因为「9 号也放得下」就上来）、338 / 364 宽 10 号；韩元英文 10 号
        #expect(plan("VND", false, 364) == .short(10))
        #expect(plan("VND", true, 321) == .short(8.5), "老规矩选 8.5 且不碰框：不许变成 9 号")
        #expect(plan("VND", true, 338) == .short(10))
        #expect(plan("VND", true, 364) == .short(10))
        #expect(plan("JPY", false, 321) == .short(10), "日元 321 中文：照旧 10 号短数，不碰框就不动")
        #expect(plan("KRW", true, 321) == .short(10))
        #expect(plan("KRW", true, 338) == .short(10))
        // 字号档：从大到小、整排一个；细档只在老规矩选中那一档的范围里
        #expect(WGShopRow.shortSizes == WGShopRow.shortSizes.sorted(by: >))
        #expect(WGShopRow.shortSizes == [10, 9.5, 9, 8.5, 8, 7.5, 7])
        #expect([10, 9.5, 9].allSatisfy { WGShopRow.oldLadderSize($0) == 10 })
        #expect([8.5, 8, 7.5].allSatisfy { WGShopRow.oldLadderSize($0) == 8.5 })
        #expect(WGShopRow.oldLadderSize(7) == 7)
        #expect(WGShopRow.minTileWidth == 28 && WGShopRow.inkGap == 0.75 && WGShopRow.fineInkGap == 1.0)
        for en in [false, true] {
            let lang = en ? "en" : "zh-Hans"
            let vnd = Self.sets.first { $0.name == "VND" }!
            let snap = StreetWidgetTimeline.project(Self.scaled(StreetWidgetSample.screen71(lang: lang), vnd), to: StreetWidgetSample.at(22, 0), calendar: cal)
            let shops = Array(snap.shops.prefix(5))
            let texts = shops.map { WGShortNumber.text($0.monthTotal, english: en) }
            #expect(!texts.contains { (t: String) -> Bool in t.contains(" ") }, "短数里没有空格")
            // 细档的门槛带着老规矩那一档的 shortNeed：9.5 / 9 带 10 号的，8 / 7.5 带 8.5 号的
            for (fine, old) in [(9.5, 10), (9, 10), (8, 8.5), (7.5, 8.5)] as [(CGFloat, CGFloat)] {
                #expect(WGShopRow.shortTierNeed(shops, english: en, size: fine) >= WGShopRow.shortNeed(shops, english: en, size: old))
            }
        }
        #expect(WGShopRow.shortSlack(english: true) == 2)
        #expect(WGShopRow.shortSlack(english: false) == 1)
    }

    /// 题 603 的算术：不碰框的门槛 = A + 4 + 2g − 2 × min(L, R)（A 量字盒宽、L / R 墨迹左右侧边距）；「45.2万」10 号左边几乎没有侧边距（L ≈ 0.09），右边「万」大（R ≈ 0.61）。
    @Test func inkNeedIsBoxPlusBorderMinusTwiceTheTighterSide() {
        let t = STType.display(10, lh: 1)
        let ink = STMeasure.inkInsets("45.2万", t)
        let a = STMeasure.width("45.2万", t)
        #expect(ink.left < 0.2 && ink.right > 0.4, "L \(ink.left) / R \(ink.right)")
        let one = [shop(1, 452_000)]
        let need = WGShopRow.inkNeed(one, english: false, size: 10)
        #expect(abs(need - (a + 4 + 2 * 0.75 - 2 * min(ink.left, ink.right))) < 0.001)
        // 盒子居中、招牌恰好这么宽：墨迹离框内沿的左右间距 = (W − A) / 2 + L − 2，正好 g
        let left = (need - a) / 2 + ink.left - 2
        #expect(abs(left - 0.75) < 0.001, "左间距 \(left)")
        // 细档按 1.0 判（比老三档的 0.75 多 2 × 0.25）：同一串字、同一字号下，细档的门槛 = 同算式里 g 换成 1.0
        let fineT = STType.display(9, lh: 1)
        let fi = STMeasure.inkInsets("45.2万", fineT)
        let fineNeed = WGShopRow.inkNeed(one, english: false, size: 9)
        #expect(abs(fineNeed - (STMeasure.width("45.2万", fineT) + 4 + 2 * 1.0 - 2 * min(fi.left, fi.right))) < 0.001)
        #expect(WGShopRow.inkGap(for: 10) == 0.75 && WGShopRow.inkGap(for: 8.5) == 0.75 && WGShopRow.inkGap(for: 7) == 0.75)
        #expect([9.5, 9, 8, 7.5].allSatisfy { WGShopRow.inkGap(for: $0) == 1.0 })
        // 取多块的最大值：最宽那块定整排的宽
        let two = [shop(1, 452_000), shop(2, 13_580_000)]
        #expect(WGShopRow.inkNeed(two, english: false, size: 10) >= WGShopRow.inkNeed(one, english: false, size: 10))
        // 墨迹宽到放不下：同一排掉一档（字号越小需要的宽越小）
        let sizes = WGShopRow.shortSizes
        let needs = sizes.map { WGShopRow.inkNeed(two, english: false, size: $0) }
        #expect(needs == needs.sorted(by: >), "字号小一档，所要的招牌宽不增")
    }

    /// 题 600 B 的门槛：写全数的那一排永远是 10 号、不压进招牌边距——差一点点放不下，整排就换短数（不缩到 8.5 / 7 号、不压边距写全）。
    /// 门槛 = `fullNeed`（去符号、10 号、不压边距，最宽那块的招牌宽）；招牌恰好放得下 → 写全（`.full` 或 `.bare`）；窄 0.25 点 → 整排短数。
    @Test func fullNumbersNeedTenPointWithoutBleedOrTheRowGoesShort() {
        func rowWidth(forTile w: CGFloat, count: Int) -> CGFloat { w * CGFloat(count) + WGShopRow.gap * CGFloat(count - 1) }
        let cal = StreetWidgetClock.calendar
        let vnd = Self.sets.first { $0.name == "VND" }!
        for en in [false, true] {
            let lang = en ? "en" : "zh-Hans"
            let snap = StreetWidgetTimeline.project(Self.scaled(StreetWidgetSample.screen71(lang: lang), vnd), to: StreetWidgetSample.at(22, 0), calendar: cal)
            for count in [5, 7] {
                let shops = Array(snap.shops.prefix(count))
                let tag = "\(en ? "en" : "zh") \(count) 块"
                let need = WGShopRow.fullNeed(shops)
                let sym = WGShopRow.symbolNeed(shops, currency: "VND")
                // 门槛就是「10 号、不压边距」：最宽那块的字宽 + 2 × 内边距
                let widest = shops.map { STMeasure.width(StreetWidgetMoney.plain($0.monthTotal), .display(10, lh: 1)) }.max() ?? 0
                #expect(abs(need - (widest + 2 * WGShopRow.tilePad)) < 0.001, "fullNeed 不压边距 \(tag)")
                let atEdge = WGShopRow.plan(shops: shops, currency: "VND", english: en, rowWidth: rowWidth(forTile: need, count: count))
                #expect(atEdge == .full || atEdge == .bare, "恰好放得下 10 号 → 写全数 \(tag)，实际 \(atEdge)")
                if sym > need - 0.25 {
                    let justShort = WGShopRow.plan(shops: shops, currency: "VND", english: en, rowWidth: rowWidth(forTile: need - 0.25, count: count))
                    var isShort = false
                    if case .short = justShort { isShort = true }
                    #expect(isShort, "差 0.25 点放不下 → 整排短数 \(tag)，实际 \(justShort)")
                }
                // 比 7 号带符号也放不下的宽，只要 10 号不压边距放不下，就绝不是 .bare（原来 7 号压边距就算写全）
                let narrower = WGShopRow.plan(shops: shops, currency: "VND", english: en, rowWidth: rowWidth(forTile: need - 1.5, count: count))
                #expect(narrower != .bare, "窄 1.5 点不再写全数 \(tag)，实际 \(narrower)")
            }
        }
        // 英镑各档都写全（一个都不换）：小号以外各中号 / 大号宽，英文 / 中文
        for en in [false, true] {
            let lang = en ? "en" : "zh-Hans"
            let base = StreetWidgetTimeline.project(StreetWidgetSample.screen71(lang: lang), to: StreetWidgetSample.at(22, 0), calendar: cal)
            for w in [321, 338, 364] as [CGFloat] {
                let medium = WGShopRow.plan(shops: Array(base.shops.prefix(5)), currency: "GBP", english: en, rowWidth: w - 26 - 118 - 14)
                #expect(medium == .full, "英镑 中号 \(Int(w)) \(en ? "en" : "zh")，实际 \(medium)")
                let large = WGShopRow.plan(shops: Array(base.shops.prefix(7)), currency: "GBP", english: en, rowWidth: w - 26)
                #expect(large == .full, "英镑 大号 \(Int(w)) \(en ? "en" : "zh")，实际 \(large)")
            }
        }
    }

    /// 店名不被招牌的边框盖掉：中号 321 宽（最窄那档）英文「Shopping」7.5 / 6.5 / 5.5 号都比招牌里看得见的宽（招牌 27.8 − 4），所以英文店名多一档 5 号收字距；
    /// 别的名字、别的尺寸前三档就放得下（不会走到第四档，样子不变）。
    @Test func englishShopNameFitsInsideTheBorderAtTheNarrowestMedium() {
        let types = WGShopTile.nameTypes(english: true)
        #expect(types.count == 4)
        #expect(WGShopTile.nameTypes(english: false).count == 3, "中文店名照旧三档")
        let visible = WGShopRow.tileWidth(rowWidth: 321 - 26 - 118 - 14, count: 5) - 4
        func w(_ name: String, _ i: Int) -> CGFloat { STMeasure.width(name, types[i]) }
        #expect(w("Shopping", 2) > visible, "5.5 号放不下（原来被盖掉两头）")
        #expect(w("Shopping", 3) <= visible, "新的一档放得下")
        for name in ["Coffee", "Grocery", "Travel", "Food", "Fun", "Gym"] {
            #expect(w(name, 2) <= visible + 2, "\(name) 前三档里就放得下，用不到第四档")
        }
        #expect(types[3].size == 5 && types[3].tracking == -0.02)
    }

    @Test func stripSymbolTakesOffTheCurrencyOnly() {
        #expect(StreetWidgetMoney.stripSymbol("VND 1,464,000", "VND") == "1,464,000")
        #expect(StreetWidgetMoney.stripSymbol("POWER · left ₩636,400 / 2,400,000", "KRW") == "POWER · left 636,400 / 2,400,000")
        #expect(StreetWidgetMoney.stripSymbol("−¥11,762,810 vs last month", "JPY") == "−11,762,810 vs last month")
        #expect(StreetWidgetMoney.stripSymbol("£392 left", "GBP") == "392 left")
        #expect(StreetWidgetMoney.stripSymbol("no IOUs", "GBP") == "no IOUs")
    }

    @Test func powerMiniFirstTwoStepsAreTheOldOnes() {
        let snap = StreetWidgetSample.screen69(lang: "en")
        let p = snap.power!
        let pairs = WGPowerMini.pairs(power: p, currency: "GBP", lang: "en")
        #expect(pairs[0].left == StreetWidgetCopy.powerLeft(p, currency: "GBP", lang: "en"))
        #expect(pairs[0].right == StreetWidgetCopy.powerRight(p, currency: "GBP", lang: "en", withPace: true))
        #expect(pairs[1].right == StreetWidgetCopy.powerRight(p, currency: "GBP", lang: "en", withPace: false))
        #expect(pairs.count >= 4)
        // 最后一档：只写「剩多少」和「剩几天」，都没有币种符号
        #expect(!pairs.last!.left.text.contains("£") && !pairs.last!.left.text.contains("/"))
        #expect(!pairs.last!.right.text.contains("£") && !pairs.last!.right.text.contains("per day"))
    }

    /// 补一：148 高的小号「本月已花」英文英镑放不下时，电力行走到的 8 / 7 号那两档：去符号、读屏仍念带 £ 的整句；第 0 档（158 及以上用的）一个字不变。
    @Test func monthPowerTiersAtThe148Height() {
        let snap = StreetWidgetSample.screen69(lang: "en")
        let p = snap.power!
        let tiers = WGMonthPower.tiers(power: p, currency: "GBP", lang: "en")
        #expect(tiers[0].left.text == "Power left £318" && tiers[0].label == nil)
        #expect(tiers[2].left.text == "Power left 318" && tiers[2].label == "Power left £318")
        #expect(tiers[3].left.text == "Power left 318" && tiers[3].label == "Power left £318")
        #expect(tiers[2].type.size == 8 && tiers[3].type.size == 7)
    }

    @Test func variantsKeepTheOldTiersFirst() {
        let v = WGVariants.amount("VND 1,733,000", bare: "1,733,000", types: TodayWidgetView.amountTypes)
        #expect(v.count == 8)
        #expect(v.prefix(4).allSatisfy { $0.text == "VND 1,733,000" })
        #expect(v.suffix(4).allSatisfy { $0.text == "1,733,000" })
        // 没有符号可去（固定账单那种纯数）= 只有原来的几档
        #expect(WGVariants.amount("1,200", bare: "1,200", types: TodayWidgetView.amountTypes).count == 4)
    }

    // MARK: 宽四

    @Test func currencyCodeAndNumberAreGluedForDisplayOnly() {
        let nb = "\u{00A0}"
        #expect("VND 1,464,000".stGlued == "VND" + nb + "1,464,000")
        #expect("+VND 3,010,000 vs last month".stGlued == "+VND" + nb + "3,010,000 vs last month")
        #expect("电力剩 VND 11,132,000".stGlued == "电力剩 VND" + nb + "11,132,000")
        #expect("−VND 5".stGlued == "−VND" + nb + "5")
        #expect("Power left VND 11,132,000 · held".stGlued == "Power left VND" + nb + "11,132,000 · held")
        // 英镑 / 日元 / 韩元带符号的、没有数的、不是币种的：原样
        for same in ["£2,874", "+£118 vs last month", "¥486,900", "₩2,491,600", "VND", "VND only", "no IOUs", "ABC 12", "xVND 5", "3 receipts · 3 stamps"] {
            #expect(same.stGlued == same, "\(same)")
        }
    }

    @Test func widgetReadLabelsStayTheFullSentence() {
        let full = WGVariants.amount("VND 1,733,000", bare: "1,733,000", types: TodayWidgetView.amountTypes)
        #expect(WGFitVariantText.readLabel(full) == "VND 1,733,000")
        let snap = StreetWidgetTimeline.project(Self.scaled(StreetWidgetSample.screen71(lang: "en"), Self.sets[1]),
                                                to: StreetWidgetSample.at(22, 0), calendar: StreetWidgetClock.calendar)
        let sub = StreetReceiptsWidgetView.largeSubVariants(snap)
        #expect(sub.count >= 3)
        #expect(WGFitVariantText.readLabel(sub) == StreetWidgetCopy.largeSub(snap), "大数右边那行：念整句，不念「3 receipts」")
        #expect(MonthWidgetView.subCandidates(snap).count == 2)
        #expect(MonthWidgetView.subCandidates(snap)[1] == StreetWidgetMoney.stripSymbol(MonthWidgetView.subCandidates(snap)[0], "VND"))
        #expect(MonthWidgetView.subCandidates(StreetWidgetSample.screen69(lang: "en"))[0] == StreetWidgetCopy.monthSub(StreetWidgetSample.screen69(lang: "en")), "英镑：第一档仍是整句")
    }

    @Test func powerBarKeepsTheUsedUpStateInTheFirstHalf() {
        for lang in ["zh-Hans", "en"] {
            var p = StreetWidgetSample.screen69(lang: lang).power!
            p.state = "out"
            for left in [-62.0, 0.0] {
                p.left = left
                let pairs = WGPowerMini.pairs(power: p, currency: "VND", lang: lang)
                let last = pairs.last!.right.text
                #expect(last.contains(lang == "en" ? "used up" : "用完了"), "\(lang) left=\(left)：最后一档「\(last)」要留着「用完了」")
                #expect(!last.contains("over") && !last.contains("多出"), "多出多少可以砍：\(last)")
            }
            // 没用完：最后一档只剩「还有 6 天」
            var q = StreetWidgetSample.screen69(lang: lang).power!
            q.state = "ok"
            #expect(!WGPowerMini.pairs(power: q, currency: "VND", lang: lang).last!.right.text.contains(" · "))
        }
    }
}
