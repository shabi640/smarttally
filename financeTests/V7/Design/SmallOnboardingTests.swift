//
//  SmallOnboardingTests.swift
//  小屏兼容档（compact-switch）件 5a：新手引导页（53 开街、56 通电）的导语 `STObLead` 和 53 三步的小字 `STObStep` 窄屏接上折行
//  （设计 DA §3 第一类 W1 / W2，compact-switch D/answers.md 1a「段尾孤字」；调查员 I 的 A3：53 中「…先记就」/「行。」）。
//  按真实字体量宽（`SmallFoldRows.rows` = `STMeasure` + `STFold.flow`）喂可用宽：页内容宽 = 屏宽 − 2 × 16（SE 343 / 393 上 361 / 402 上 370）；
//  步骤小字宽 = 页内容宽 − 边 2 × 3 − 内边距 2 × 15 − 图标 44 − 间距 12（SE 251 / 393 上 269 / 402 上 278）。只在 393 上出的毛病按 393 的宽断言（D1 Q2）。
//  排版部分（UIHostingController）：窄屏放得下 = 原来的视图；402 及更宽（`stNarrow` = false）原来的视图不动；系统自己折得合规（SE 上 53 中「记就行。」）留原视图。
//  跑法：bash scripts/v7/test.sh financeTests/SmallOnboardingTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("小屏 · 引导页导语和步骤小字", .v7Serial)
struct SmallOnboardingTests {

    private static let leadStyle = STType.sans(.medium, 14, lh: 1.65)
    private static let subStyle = STType.mono(10, lh: 1.5, em: 0.04)

    private func rows(_ text: String, _ style: STType, in maxWidth: CGFloat, orphans: Bool = true) -> [String] {
        SmallFoldRows.rows(text, style, in: maxWidth, orphans: orphans)
    }

    /// 原来的 `Text` 在宽 `width` 里折行时系统报的宽 / 高。
    private func system(_ text: String, _ style: STType, width: CGFloat) -> CGSize {
        UIHostingController(rootView: STRich.plain(text).stType(style)).sizeThatFits(in: CGSize(width: width, height: 10_000))
    }

    // MARK: 导语（A3：53 中）

    @Test func leadOn393ZhNeverEndsOnTheLoneXing() {
        let zh = OnboardingCopy.startLead(lang: "zh-Hans")
        let plain = rows(zh, Self.leadStyle, in: 361, orphans: false)
        let fixed = rows(zh, Self.leadStyle, in: 361)
        Attachment.record((plain + ["---"] + fixed).joined(separator: "\n") + "\n", named: "x4-53zh-lead-rows.txt")
        // 改前：393 排成「…不用建分类，先记就」/「行。」（末行孤字）
        #expect(plain.last == "行。")
        // 现在：把前面两个字带下去
        #expect(fixed.count == plain.count)
        #expect(fixed.last == "记就行。")
        #expect(fixed.joined() == zh)
    }

    @Test func leadOnSEAndOn402AlreadyEndOnAWholeWord() {
        let zh = OnboardingCopy.startLead(lang: "zh-Hans")
        for w in [343.0, 370.0] as [CGFloat] {
            #expect(rows(zh, Self.leadStyle, in: w, orphans: false) == rows(zh, Self.leadStyle, in: w))
            #expect((rows(zh, Self.leadStyle, in: w).last ?? "").count >= 3)
        }
    }

    @Test func noLeadEndsOnAnOrphanOnTheNarrowWidths() {
        for lang in ["zh-Hans", "en"] {
            for text in [OnboardingCopy.startLead(lang: lang), OnboardingCopy.powerLead(lang: lang)] {
                for w in [343.0, 361.0] as [CGFloat] {
                    let last = rows(text, Self.leadStyle, in: w).last ?? ""
                    #expect(lang == "en" ? last.contains(" ") || last.count > 6 : last.count >= 2, "末行不能只剩一个字 / 一个短词")
                }
            }
        }
    }

    @Test func leadSystemWrapOnSEIsCompliantSoTheOriginalStays() throws {
        // SE 343：系统自己折出来末行「记就行。」，合规 ⇒ 窄屏还是原来那个 Text（逐像素相同）
        let zh = OnboardingCopy.startLead(lang: "zh-Hans")
        let narrow = try #require(SmallFoldRows.render(STObLeadText(text: zh), width: 343, english: false))
        let original = try #require(SmallFoldRows.render(STRich.plain(zh).stType(Self.leadStyle), width: 343, english: false))
        #expect(SmallFoldRows.diffPixels(narrow, original) == 0)
    }

    @Test func leadOn393ZhIsDrawnAsTheFoldedLinesAndOn402TheOriginal() throws {
        let zh = OnboardingCopy.startLead(lang: "zh-Hans")
        let narrow = try #require(SmallFoldRows.render(STObLeadText(text: zh), width: 361, english: false))
        let folded = try #require(SmallFoldRows.render(
            STFoldLines(atoms: STFold.atoms(zh), style: Self.leadStyle, label: zh, avoidOrphan: true), width: 361, english: false))
        let original = try #require(SmallFoldRows.render(STRich.plain(zh).stType(Self.leadStyle), width: 361, english: false))
        #expect(SmallFoldRows.diffPixels(narrow, folded) == 0)
        #expect(SmallFoldRows.diffPixels(narrow, original) > 20)
        // 402（stNarrow = false）：原来的 Text，和宽无关
        let wide = try #require(SmallFoldRows.render(STObLeadText(text: zh), width: 370, narrow: false, english: false))
        let wideOriginal = try #require(SmallFoldRows.render(STRich.plain(zh).stType(Self.leadStyle), width: 370, narrow: false, english: false))
        #expect(SmallFoldRows.diffPixels(wide, wideOriginal) == 0)
        // 402 的宽上窄屏那一支也是原视图（放得下 / 折得合规）
        let n402 = try #require(SmallFoldRows.render(STObLeadText(text: zh), width: 370, english: false))
        #expect(SmallFoldRows.diffPixels(n402, wideOriginal) == 0)
    }

    @Test func leadKeepsItsHeightOn393() {
        // 接管之后两种折法行数一样（4 行？以排出来的为准）：整段一样高
        for lang in ["zh-Hans", "en"] {
            let text = OnboardingCopy.startLead(lang: lang)
            let en = lang == "en"
            let a = SmallFoldRows.height(STObLeadText(text: text), width: 361, narrow: true, english: en)
            let b = SmallFoldRows.height(STObLeadText(text: text), width: 361, narrow: false, english: en)
            #expect(abs(a - b) < 0.6)
        }
    }

    @Test func leadLabelIsTheOriginalSentence() {
        let zh = OnboardingCopy.startLead(lang: "zh-Hans")
        let t = STFoldText(zh, style: Self.leadStyle, avoidOrphan: true, hyphen: .whenSplit, original: STRich.plain(zh).stType(Self.leadStyle))
        #expect(t.label == zh)
    }

    // MARK: 53 三步的小字（D/answers.md 1a C6：53 英「"Starbucks 32" · +1 stamp」）

    @Test func firstStepSubEnOn393BreaksAfterTheKeeperAndKeepsTheStampTogether() {
        let sub = OnboardingCopy.startSteps(lang: "en")[0].sub
        #expect(sub == "Tap a sign, or tell the Keeper \"Coffee 32\" · +1 stamp")
        let r = rows(sub, Self.subStyle, in: 269)
        Attachment.record(r.joined(separator: "\n") + "\n", named: "x4-53en-step1-rows.txt")
        #expect(r == ["Tap a sign, or tell the Keeper", "\"Coffee 32\" · +1 stamp"])
        // 改前（W1 没带段尾孤字）：「…Keeper "Starbucks」/「32" · +1 stamp」之类，不是这个样子
        // SE 251：同一条规矩
        let se = rows(sub, Self.subStyle, in: 251)
        #expect(se.last?.hasSuffix("· +1 stamp") == true)
        #expect(se.allSatisfy { !$0.hasPrefix("·") && !$0.hasPrefix("32\"") })
        // 402 278：照旧不走这一支（窄屏分支走不到），这里只看纯函数：一行放不下也不拆「·」
        #expect(rows(sub, Self.subStyle, in: 278).allSatisfy { !$0.hasPrefix("·") })
    }

    @Test func noStepSubBreaksAnywhereButAfterTheDotOnTheNarrowWidths() {
        for lang in ["zh-Hans", "en"] {
            for step in OnboardingCopy.startSteps(lang: lang) {
                for w in [251.0, 269.0] as [CGFloat] {
                    let r = rows(step.sub, Self.subStyle, in: w)
                    #expect(r.allSatisfy { !$0.hasPrefix("·") }, "「·」不出现在行首")
                    #expect(r.joined(separator: " ").replacingOccurrences(of: " ", with: "") == step.sub.replacingOccurrences(of: " ", with: ""))
                }
            }
        }
    }

    @Test func stepSubOn393IsDrawnAsTheFoldedLinesAndOn402TheOriginal() throws {
        let sub = OnboardingCopy.startSteps(lang: "en")[0].sub
        let narrow = try #require(SmallFoldRows.render(STObStepSub(text: sub), width: 269))
        let folded = try #require(SmallFoldRows.render(STFoldLines(atoms: STFold.atoms(sub), style: Self.subStyle, label: sub, avoidOrphan: true), width: 269))
        let original = try #require(SmallFoldRows.render(STRich.plain(sub).stType(Self.subStyle), width: 269))
        #expect(SmallFoldRows.diffPixels(narrow, folded) == 0)
        #expect(SmallFoldRows.diffPixels(narrow, original) > 20)
        // 402（278，stNarrow = false）：505 起宽屏也判系统折得合不合规 —— 第 1 步系统把「"Coffee 32"」拆开，宽屏也接管（和 269 上的画法一样）；
        // 放得下一行的（第 3 步）仍是原视图
        let wide = try #require(SmallFoldRows.render(STObStepSub(text: sub), width: 269, narrow: false))
        #expect(SmallFoldRows.diffPixels(wide, folded) == 0)
        let one = OnboardingCopy.startSteps(lang: "en")[2].sub
        let wideOne = try #require(SmallFoldRows.render(STObStepSub(text: one), width: 278, narrow: false))
        let wideOneOriginal = try #require(SmallFoldRows.render(STRich.plain(one).stType(Self.subStyle), width: 278, narrow: false))
        #expect(SmallFoldRows.diffPixels(wideOne, wideOneOriginal) == 0)
    }

    @Test func stepSubWhereTheSystemWrapsCompliantlyKeepsTheOriginalAndTheOthersAreTakenOver() throws {
        // `judgeDots: true`：带「 · 」的串也先判系统折得合不合规。系统自己排得合规的一个像素不挪，违规的接管：
        //  · 第 1 步（2026-12-16 前是 "Starbucks 32"）：SE（251）原来系统折得合规 ⇒ 原视图，现在 "Coffee 32" 也被拆 ⇒ 接管；393（269）一直是接管（上面那条）；
        //  · 第 2 步 393（269）：系统折成「…no-spend day ·」/「+1 seal」（合规）⇒ 原视图；SE（251）：系统折成「…no-spend」/「day · +1 seal」（拆了「 · 」之间的一段）⇒ 接管。
        let steps = OnboardingCopy.startSteps(lang: "en")
        func drawn(_ i: Int, _ w: CGFloat) throws -> (narrow: Data, original: Data) {
            let sub = steps[i].sub
            let narrow = try #require(SmallFoldRows.render(STObStepSub(text: sub), width: w))
            let original = try #require(SmallFoldRows.render(STRich.plain(sub).stType(Self.subStyle), width: w))
            return (narrow, original)
        }
        // 2026-12-16 起第 1 步的例句是 "Coffee 32"（RULINGS 第 225 条）：SE（251）上系统把「32"」单独甩到下一行（拆了例句）⇒ 也接管，
        // 画成「…the Keeper」/「"Coffee 32" · +1 stamp」（上面 `rows(…, in: 251)` 那两行）。
        let se1 = try drawn(0, 251)
        #expect(SmallFoldRows.diffPixels(se1.narrow, se1.original) > 20)
        let m2 = try drawn(1, 269)
        #expect(SmallFoldRows.diffPixels(m2.narrow, m2.original) == 0)
        let se2 = try drawn(1, 251)
        #expect(SmallFoldRows.diffPixels(se2.narrow, se2.original) > 20)
        // 接管之后的行：「22:00 reminder ·」/「even on a no-spend day · +1 seal」
        #expect(rows(steps[1].sub, Self.subStyle, in: 251) == ["22:00 reminder ·", "even on a no-spend day · +1 seal"])
        #expect(rows(steps[1].sub, Self.subStyle, in: 269) == ["22:00 reminder · even on a no-spend day ·", "+1 seal"])
    }

    @Test func stepSubThatFitsOneLineIsTheOriginalOnNarrow() throws {
        // 第 3 步「Say "power 1200 this month"」393 / SE 都放得下一行 ⇒ 窄屏和 402 一样（原视图）
        let sub = OnboardingCopy.startSteps(lang: "en")[2].sub
        let narrow = try #require(SmallFoldRows.render(STObStepSub(text: sub), width: 251))
        let original = try #require(SmallFoldRows.render(STRich.plain(sub).stType(Self.subStyle), width: 251))
        #expect(SmallFoldRows.diffPixels(narrow, original) == 0)
    }

    @Test func stepSubLabelIsTheOriginalSentence() {
        let sub = OnboardingCopy.startSteps(lang: "en")[0].sub
        let t = STFoldText(sub, style: Self.subStyle, avoidOrphan: true, hyphen: .whenSplit, original: STRich.plain(sub).stType(Self.subStyle))
        #expect(t.label == sub)
    }

    // MARK: 卯 · 144 ②：矮屏档币种提前

    /// 只有矮屏档（SE）把币种那一块提前到三张卡前面；别的机器顺序不变。
    @Test func currencyComesBeforeTheCardsOnlyOnTheShortScreen() {
        let se = STPhoneTier.metrics(windowHeight: 667, safeTop: 20, safeBottom: 0)
        #expect(OnboardingStartOrder.currencyFirst(compactHeight: se.compactHeight))
        #expect(!OnboardingStartOrder.currencyFirst(compactHeight: STPaneMetrics.phone.compactHeight))
        let m393 = STPhoneTier.metrics(windowHeight: 852, safeTop: 59, safeBottom: 34)
        #expect(!OnboardingStartOrder.currencyFirst(compactHeight: m393.compactHeight))
    }

    /// 两种顺序摆出来的先后：用一个标尺视图把「币种」「卡」两块的 y 量出来。
    @Test func middleBlocksSwapOrder() {
        struct Probe: View {
            let first: Bool
            var body: some View {
                STFlow {
                    OnboardingStartMiddlePreview(currencyFirst: first)
                }
                .frame(width: 300)
            }
        }
        func order(_ first: Bool) -> [String] {
            var ys: [String: CGFloat] = [:]
            let host = UIHostingController(rootView: Probe(first: first).onPreferenceChange(OnboardingProbeKey.self) { ys = $0 })
            let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 300, height: 600))
            window.rootViewController = host
            window.makeKeyAndVisible()
            host.view.layoutIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
            window.isHidden = true
            return ys.sorted { $0.value < $1.value }.map(\.key)
        }
        #expect(order(true) == ["currency", "cards"])
        #expect(order(false) == ["cards", "currency"])
    }
}

private struct OnboardingProbeKey: PreferenceKey {
    static let defaultValue: [String: CGFloat] = [:]
    static func reduce(value: inout [String: CGFloat], nextValue: () -> [String: CGFloat]) { value.merge(nextValue()) { $1 } }
}

private struct OnboardingStartMiddlePreview: View {
    let currencyFirst: Bool
    var body: some View {
        OnboardingStartMiddle(currencyFirst: currencyFirst, cards: { probe("cards") }, currency: { probe("currency") })
    }
    private func probe(_ name: String) -> some View {
        Color.clear.frame(height: 40)
            .background(GeometryReader { g in Color.clear.preference(key: OnboardingProbeKey.self, value: [name: g.frame(in: .global).minY]) })
    }
}
