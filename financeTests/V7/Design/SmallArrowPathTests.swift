//
//  SmallArrowPathTests.swift
//  小屏兼容档（compact-switch）X6 笔 1：「›」路径和界面上的名字（钮名 / 页名 / App 名 / 产品名）窄屏上一整块不拆、「›」留在上一行行尾不出现在行首
//  （设计 compact-switch D/answers.md 2.5；DA §3 W1 / W3，D1 Q10：206 英「…› Back」/「Tap ›…」、146 中「Apple」/「账户」、206 中「添加快」/「捷指令」、112 英「Smart」/「Tally Monthly」）。
//  可用宽（按真实界面量的，393 / SE，D1 Q2）：
//   · 206 第 2 步三行按法的路径：页内容宽（SE 343 / 393 上 361 / 402 上 370）− 卡左右各 15 − 号块 30 − 间距 12 − 竖线那一栏 14 = SE 257 / 393 上 275 / 402 上 284；
//   · 206 第 1 步的小字：同上不带那 14 = SE 271 / 393 上 289；
//   · 146 自动续的说明：页内容宽 SE 343 / 393 上 361；
//   · 112 去处条标题：掌柜页内容宽 − 竖栏 = SE 297 / 393 上 315，− 左右各 13 − 图标 26 − 两个间距 20 − 右箭头 16 = SE 208 / 393 上 226。
//  纯函数部分按真实字体量宽逐行断言；排版部分（UIHostingController）：系统折得合规 / 窄屏放得下 = 原视图，402 及更宽（`stNarrow` = false）= 原来的视图。
//  跑法：bash scripts/v7/test.sh financeTests/SmallArrowPathTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("小屏 · 「›」路径和名字", .v7Serial)
struct SmallArrowPathTests {

    private static let hint = STType.mono(10, lh: 1.6, em: 0.04)
    private static let note = STType.mono(10, lh: 1.6, em: 0.04)
    private static let stripTitle = STType.sans(.black, 14, lh: 1.25)

    /// 每一行的字（`STFold.flow`，按真实字体量宽；`glueArrows` 同界面）。
    private func rows(_ text: String, _ style: STType, blocks: [String] = [], glue: Bool = true, in maxWidth: CGFloat, orphans: Bool = true) -> [String] {
        let atoms = STFold.atoms(text, blocks: blocks, glueArrows: glue)
        let space = STMeasure.width(" ", style)
        let f = STFold.flow(atoms: atoms, widths: atoms.map { STMeasure.width($0.text, style) }, space: space, maxWidth: maxWidth, avoidOrphan: orphans)
        return f.ranges.map { r in
            r.map { i in atoms[i].text + (i < r.upperBound - 1 && atoms[i].gapAfter ? " " : "") }.joined()
        }
    }

    private func way(_ lang: String, _ index: Int) -> ShortcutsGuideWay { ShortcutsGuideCopy.scanWays(lang: lang)[index] }

    // MARK: 206 英：三条路径

    @Test func englishWayPathsNeverStartALineWithTheArrowOrSplitAName() {
        for w in [275.0, 257.0] as [CGFloat] {
            for index in 0..<3 {
                let p = way("en", index)
                let r = rows(p.path, Self.hint, blocks: p.pathBlocks, in: w)
                Attachment.record(r.joined(separator: "\n") + "\n", named: "x6-206en-path\(index)-\(Int(w)).txt")
                #expect(r.allSatisfy { !$0.hasPrefix("›") }, "「›」不出现在行首 index=\(index) w=\(w)")
                let glued = r.joined(separator: "\n")
                for name in p.pathBlocks where name.contains(" ") {
                    // 名字里的空格处不换行：把名字里的空格换成换行，整串里不该出现
                    #expect(!glued.contains(name.replacingOccurrences(of: " ", with: "\n")), "\(name) 不被断开 w=\(w)")
                }
                #expect(r.joined(separator: " ") == p.path)
            }
        }
    }

    @Test func backTapPathOn393IsTwoLinesBrokenAfterTheArrow() {
        let p = way("en", 2)
        #expect(p.path == "Settings › Accessibility › Touch › Back Tap › Double Tap › pick it")
        // 改前（系统折法）：「…› Back」/「Tap › Double Tap › pick it」；改后：断在「Touch ›」后面，「Back Tap」不拆
        let r = rows(p.path, Self.hint, blocks: p.pathBlocks, in: 275)
        #expect(r == ["Settings › Accessibility › Touch ›", "Back Tap › Double Tap › pick it"])
        // 不开 `glueArrows` 也不传块：旧的排法，「Back」/「Tap」被拆开
        let old = rows(p.path, Self.hint, glue: false, in: 275)
        #expect(old.contains { $0.hasSuffix(" Back") || $0.hasPrefix("Tap") })
    }

    @Test func actionButtonAndControlCentrePathsKeepTheirNames() {
        let action = way("en", 1)
        let r = rows(action.path, Self.hint, blocks: action.pathBlocks, in: 275)
        #expect(r.joined(separator: " ") == action.path)
        #expect(r.allSatisfy { !$0.hasPrefix("›") && !$0.hasSuffix(" Action") && !$0.hasPrefix("Button") })
        let control = way("en", 0)
        let c = rows(control.path, Self.hint, blocks: control.pathBlocks, in: 275)
        #expect(c.allSatisfy { !$0.hasPrefix("›") && !$0.hasSuffix(" Add") && !$0.hasSuffix(" Add a") && !$0.hasPrefix("a Control") && !$0.hasPrefix("Control") })
    }

    // MARK: 206 中：第 1 步小字里的按钮名

    @Test func chineseStepOneHintKeepsTheButtonNameWhole() throws {
        let step = ShortcutsGuideCopy.scanSteps(lang: "zh-Hans")[0]
        let s = try #require(step.hint)
        #expect(s == "点了会离开 App，去「快捷指令」；在那儿点「添加快捷指令」")
        // 改前：「…在那儿点「添加快」/「捷指令」」；改后：整个「添加快捷指令」落到第二行
        let old = rows(s, Self.hint, glue: false, in: 289)
        #expect(old.last == "捷指令」")
        let new = rows(s, Self.hint, blocks: step.hintBlocks, glue: false, in: 289)
        #expect(new == ["点了会离开 App，去「快捷指令」；在那儿点", "「添加快捷指令」"])
        // SE（271）也一样不拆
        let se = rows(s, Self.hint, blocks: step.hintBlocks, glue: false, in: 271)
        Attachment.record(se.joined(separator: "\n") + "\n", named: "x6-206zh-step1-271.txt")
        #expect(se.last == "「添加快捷指令」")
        #expect(se.allSatisfy { !$0.hasSuffix("「添加快") && !$0.hasPrefix("捷指令」") })
    }

    @Test func englishStepOneHintKeepsAddShortcutWhole() {
        let step = ShortcutsGuideCopy.scanSteps(lang: "en")[0]
        let s = step.hint ?? ""
        #expect(s == "This leaves the app for Shortcuts; tap Add Shortcut there")
        let new = rows(s, Self.hint, blocks: step.hintBlocks, glue: false, in: 289)
        Attachment.record(new.joined(separator: "\n") + "\n", named: "x6-206en-step1-289.txt")
        #expect(new == ["This leaves the app for Shortcuts; tap", "Add Shortcut there"])
        // 改前：「…tap Add」/「Shortcut there」
        #expect(rows(s, Self.hint, glue: false, in: 289, orphans: true).last == "Shortcut there")
    }

    // MARK: 146 中：自动续的说明

    @Test func chineseRenewNoteBreaksAfterTheArrowAndKeepsAppleAccountWhole() {
        let s = PaywallCopy.renewNote(price: "£2.99", "zh-Hans")
        let blocks = PaywallCopy.renewNoteBlocks("zh-Hans")
        let new = rows(s, Self.note, blocks: blocks, in: 361)
        Attachment.record(new.joined(separator: "\n") + "\n", named: "x6-146zh-note-361.txt")
        // 改前：「…在 iPhone「设置 › Apple」/「账户 › 订阅」里随时能取消。…」
        let old = rows(s, Self.note, glue: false, in: 361)
        #expect(old[0].hasSuffix("Apple") || old[1].hasPrefix("账户"))
        #expect(new[0].hasSuffix("在 iPhone「设置 ›"))
        #expect(new[1].hasPrefix("Apple 账户 › 订阅」里随时能取消。"))
        #expect(new.allSatisfy { !$0.hasPrefix("›") })
        #expect(new.last?.count ?? 0 >= 2)
        // SE（343）：名字也不拆
        let se = rows(s, Self.note, blocks: blocks, in: 343)
        #expect(se.allSatisfy { !$0.hasPrefix("›") && !$0.hasSuffix("Apple") && !$0.hasPrefix("账户") })
        #expect(se.joined().replacingOccurrences(of: " ", with: "") == s.replacingOccurrences(of: " ", with: ""))
    }

    @Test func englishRenewNoteKeepsApplesAccountWhole() {
        let s = PaywallCopy.renewNote(price: "£2.99", "en")
        let blocks = PaywallCopy.renewNoteBlocks("en")
        for w in [361.0, 343.0] as [CGFloat] {
            let r = rows(s, Self.note, blocks: blocks, in: w)
            Attachment.record(r.joined(separator: "\n") + "\n", named: "x6-146en-note-\(Int(w)).txt")
            #expect(r.allSatisfy { !$0.hasPrefix("›") && !$0.hasSuffix("Apple") && !$0.hasPrefix("Account") })
        }
    }

    // MARK: 112 英：去处条标题

    @Test func subscriptionStripTitleBreaksAfterTheDotAndKeepsTheProductNameWhole() {
        let s = KeeperSubscriptionCopy.manageTitle("en")
        #expect(s == "Subscription · Smart Tally Monthly")
        for w in [226.0, 208.0] as [CGFloat] {
            let r = rows(s, Self.stripTitle, glue: true, in: w, orphans: false)
            Attachment.record(r.joined(separator: "\n") + "\n", named: "x6-112en-title-\(Int(w)).txt")
            #expect(r == ["Subscription ·", "Smart Tally Monthly"], "w=\(w)")
        }
        // 402（宽得多）一行放得下的别的标题不动：「Fixed bill · Netflix £15.99」
        #expect(rows("Fixed bill · Netflix £15.99", Self.stripTitle, in: 226) == ["Fixed bill · Netflix £15.99"])
        // 中文「订阅 · Smart Tally 月付」226 里一行放得下
        #expect(rows(KeeperSubscriptionCopy.manageTitle("zh-Hans"), Self.stripTitle, in: 226).count == 1)
    }

    // MARK: 视图：原视图保住

    private func render<V: View>(_ v: V, width: CGFloat, narrow: Bool = true, english: Bool = true) throws -> Data {
        try #require(SmallFoldRows.render(v, width: width, narrow: narrow, english: english))
    }

    @Test func wideScreensAreTheOriginalView() throws {
        let s = PaywallCopy.renewNote(price: "£2.99", "zh-Hans")
        let blocks = PaywallCopy.renewNoteBlocks("zh-Hans")
        let wide = try render(PaywallRenewNote(text: s, blocks: blocks), width: 370, narrow: false, english: false)
        let original = try render(STNote(s), width: 370, narrow: false, english: false)
        // 505 · 订阅页三处折行点对 402 开放（寅）：146 中 402 应变（「Apple 账户」不拆、「›」留行尾），不再等于原来的 STNote
        #expect(SmallFoldRows.diffPixels(wide, original) > 0, "146 中 402 应变")
        let title = KeeperSubscriptionCopy.manageTitle("en")
        let a = try render(KeeperGoStripTitle(text: title), width: 226, narrow: false)
        let b = try render(Text(verbatim: title).stType(Self.stripTitle), width: 226, narrow: false)
        // 卯：402 上系统自己折成「Subscription · Smart」/「Tally Monthly」（产品名被拆）；最后一段的空格换成不断开的空格后，折成「Subscription ·」/「Smart Tally Monthly」，所以 112 英 402 应变
        #expect(SmallFoldRows.diffPixels(a, b) > 0, "112 英 402 应变")
        let c0 = try render(Text(verbatim: KeeperGoStripTitle.glued(title, lineWidth: 226)).stType(Self.stripTitle), width: 226, narrow: false)
        #expect(SmallFoldRows.diffPixels(a, c0) == 0, "112 英 402 = 最后一段粘住的原视图")
        let p = way("en", 2)
        let c = try render(ShortcutsGuideHint(text: p.path, gap: 1, blocks: p.pathBlocks, glueArrows: true), width: 284, narrow: false)
        let d = try render(ShortcutsGuideHint(text: p.path, gap: 1), width: 284, narrow: false)
        // 8ea6095a 起快捷指令引导的折行件对 402 也开放（「›」留行尾、界面上的名字不拆），206 英路径 402 应变（开工头上这一条就红，只改断言）
        #expect(SmallFoldRows.diffPixels(c, d) > 0, "206 英路径 402 应变")
    }

    @Test func englishRenewNoteKeepsTheOriginalViewWhereTheSystemWrapsCompliantly() throws {
        // 146 英在 393（361）：系统折成「…(Settings ›」/「Apple Account › Subscriptions)…」，合规 ⇒ 还是原来那个 `STNote`，一个像素不挪
        // （句子里「on-device」带连字符：`hyphen: .whenSplit` 才不被一刀切接管）
        let s = PaywallCopy.renewNote(price: "£2.99", "en")
        let blocks = PaywallCopy.renewNoteBlocks("en")
        let narrow = try render(PaywallRenewNote(text: s, blocks: blocks), width: 361)
        let original = try render(STNote(s), width: 361, narrow: false)
        #expect(SmallFoldRows.diffPixels(narrow, original) == 0)
    }

    @Test func narrowTakesOverOnlyWhereTheSystemWrapsWrongly() throws {
        // 206 英 Back Tap（275）：系统折在「Back」/「Tap」之间 ⇒ 接管，和原视图不同
        let p = way("en", 2)
        let taken = try render(ShortcutsGuideHint(text: p.path, gap: 1, blocks: p.pathBlocks, glueArrows: true), width: 275)
        let plain = try render(ShortcutsGuideHint(text: p.path, gap: 1), width: 275)
        #expect(SmallFoldRows.diffPixels(taken, plain) > 20, "Back Tap 路径窄屏接管")
        // 206 英 Action Button（275）：系统折得合规 ⇒ 原视图，一个像素不挪
        let q = way("en", 1)
        let kept = try render(ShortcutsGuideHint(text: q.path, gap: 1, blocks: q.pathBlocks, glueArrows: true), width: 275)
        let keptPlain = try render(ShortcutsGuideHint(text: q.path, gap: 1), width: 275)
        #expect(SmallFoldRows.diffPixels(kept, keptPlain) == 0, "Action Button 路径窄屏留原视图")
        // 一行放得下：原视图
        let one = try render(ShortcutsGuideHint(text: q.path, gap: 1, blocks: q.pathBlocks, glueArrows: true), width: 400)
        let onePlain = try render(ShortcutsGuideHint(text: q.path, gap: 1), width: 400)
        #expect(SmallFoldRows.diffPixels(one, onePlain) == 0)
    }

    @Test func titlesWithoutDotsOrArrowsAreTheOriginalViewOnNarrow() throws {
        for t in ["Fixed bill", "订阅", "Cancel the subscription now please do"] {
            let a = try render(KeeperGoStripTitle(text: t), width: 150)
            let b = try render(Text(verbatim: t).stType(Self.stripTitle), width: 150)
            #expect(SmallFoldRows.diffPixels(a, b) == 0, "不带「 · 」「 › 」的标题是原视图")
        }
    }

    @Test func labelsAreTheOriginalSentences() {
        let s = PaywallCopy.renewNote(price: "£2.99", "zh-Hans")
        #expect(STFoldText(s, style: Self.note, blocks: PaywallCopy.renewNoteBlocks("zh-Hans"), avoidOrphan: true, glueArrows: true, original: Text(verbatim: s)).label == s)
        let t = KeeperSubscriptionCopy.manageTitle("en")
        #expect(STFoldText(t, style: Self.stripTitle, judgeDots: true, glueArrows: true, original: Text(verbatim: t)).label == t)
    }

    // MARK: 纯函数：「›」跟着前一块

    @Test func arrowIsGluedToThePreviousBlock() {
        let atoms = STFold.atoms("Settings › Back Tap › pick it", blocks: ["Back Tap"], glueArrows: true)
        // 「Settings」和「›」之间、「Tap」和「›」之间只有最后一级退路；「›」后面才是正常断点
        #expect(atoms.map(\.text) == ["Settings", "›", "Back", "Tap", "›", "pick", "it"])
        #expect(atoms.map(\.breakAfter) == [3, 0, 1, 3, 0, 0, nil])
        let plain = STFold.atoms("Settings › Back Tap › pick it", blocks: ["Back Tap"])
        #expect(plain.map(\.breakAfter) == [0, 0, 1, 0, 0, 0, nil], "不开 glueArrows = 旧排法")
    }

    // MARK: 卯：112 英最后一段粘空格

    @Test func gluedLastSegmentKeepsTheProductNameTogether() {
        let t = KeeperSubscriptionCopy.manageTitle("en")
        let g = KeeperGoStripTitle.glued(t, lineWidth: 226)
        #expect(g != t)
        #expect(g.replacingOccurrences(of: "\u{00A0}", with: " ") == t, "只是空格换了样子")
        #expect(g.hasPrefix(t.components(separatedBy: " · ")[0] + " · "), "「 · 」前后的空格不动")
        // 没有「 · 」、最后一段没空格：原样
        #expect(KeeperGoStripTitle.glued("Fixed bill", lineWidth: 226) == "Fixed bill")
        #expect(KeeperGoStripTitle.glued("Plan · Monthly", lineWidth: 226) == "Plan · Monthly")
        // 最后一段自己比一行还宽：不换
        #expect(KeeperGoStripTitle.glued(t, lineWidth: 40) == t)
        // 没量到（无穷大）当放得下
        #expect(KeeperGoStripTitle.glued(t, lineWidth: .infinity) == g)
    }

    /// 不断开的空格和普通空格一样宽（字体里同一档，没有掉到别的字体）。
    @Test func nonBreakingSpaceIsAsWideAsASpace() {
        let a = STMeasure.width("Smart Tally Monthly", Self.stripTitle)
        let b = STMeasure.width("Smart\u{00A0}Tally\u{00A0}Monthly", Self.stripTitle)
        #expect(abs(a - b) < 0.01, "量到 \(a) 对 \(b)")
    }

    /// 402 的宽上折成「Subscription ·」/「Smart Tally Monthly」。
    @Test func subscription112On402FoldsAfterTheDot() throws {
        let title = KeeperSubscriptionCopy.manageTitle("en")
        let host = UIHostingController(rootView: Text(verbatim: KeeperGoStripTitle.glued(title, lineWidth: 226)).stType(Self.stripTitle))
        let one = host.sizeThatFits(in: CGSize(width: 10_000, height: 10_000)).height
        let two = host.sizeThatFits(in: CGSize(width: 226, height: 10_000)).height
        #expect(two > one * 1.5 && two < one * 2.5, "两行")
        // 第一行是「Subscription ·」：把第一段 + 「 ·」单独量，一定比整句第一行窄；整句在 226 里被粘住的最后一段整块落到第二行
        let first = STMeasure.width(title.components(separatedBy: " · ")[0] + " ·", Self.stripTitle)
        let lastBlock = STMeasure.width(title.components(separatedBy: " · ")[1], Self.stripTitle)
        #expect(first + 4 + lastBlock > 226, "两块放不进一行，最后一段整块下去")
        #expect(lastBlock <= 226)
    }
}
