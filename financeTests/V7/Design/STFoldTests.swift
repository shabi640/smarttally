//
//  STFoldTests.swift
//  下一版 · 小屏这一批的地基：窄屏共用折行件（W1 / W2 / W3 + D1 Q12 / Q13）。
//
//  纯函数部分不用模拟器：宽按一个假的量法喂（等宽 11 号：英文 / 数字 / 符号 6.6、汉字 11.44，一个空格 6.6），可用宽按两种窄屏各喂一份 ——
//  页头小字那一格的左段（375 宽屏 217、393 宽屏 235）、小票里一行字的宽（375 → 297 − 28 = 269，393 → 315 − 28 = 287）。
//  只在 393 上出的毛病（89 英「late-night」、93 / 94 英孤词、43 英「to goat」…）靠这里钉（D1 Q2）。
//  排版部分（`STFoldText` 一行放得下 = 原视图、放不下 = 一段一段摆）在 UIHostingController 里按 SwiftUI 实际量的宽验。
//  跑法：bash scripts/v7/test.sh financeTests/STFoldTests
//

import Testing
import SwiftUI
import UIKit
@testable import finance

@MainActor
@Suite("窄屏共用折行件", .v7Serial)
struct STFoldTests {

    // MARK: 假的量法

    private func isCJK(_ c: Character) -> Bool { c.unicodeScalars.contains { STVerticalText.isUpright($0) } }
    private func width(_ text: String) -> CGFloat {
        text.reduce(CGFloat(0)) { $0 + (isCJK($1) ? 11.44 : 6.6) }
    }
    private let space: CGFloat = 6.6

    private func widths(_ atoms: [STFold.Atom]) -> [CGFloat] { atoms.map { width($0.text) } }

    /// 排好之后每一行的字（块之间有空格的补一个空格）。
    private func rows(_ text: String, blocks: [String] = [], in maxWidth: CGFloat, orphans: Bool = false) -> [String] {
        let atoms = STFold.atoms(text, blocks: blocks)
        let f = STFold.flow(atoms: atoms, widths: widths(atoms), space: space, maxWidth: maxWidth, avoidOrphan: orphans)
        return f.ranges.map { r in
            r.map { i in atoms[i].text + (i < r.upperBound - 1 && atoms[i].gapAfter ? " " : "") }.joined()
        }
    }

    // MARK: 切原子

    @Test func dottedStringCutsAtDotsAndKeepsTheDotOnTheUpperLine() {
        let atoms = STFold.atoms("11.24 TUE · 22:10 · 收摊时间")
        #expect(atoms.map(\.text) == ["11.24", "TUE ·", "22:10 ·", "收", "摊", "时", "间"])
        // 段与段之间 = 正常断点（0）；段内只是退路（空格 1、按字 2）；最后一块不许再断
        #expect(atoms.map(\.breakAfter) == [1, 0, 0, 2, 2, 2, nil])
        #expect(atoms.map(\.gapAfter) == [true, true, true, false, false, false, false])
    }

    @Test func atomsJoinBackToTheOriginalSentence() {
        for s in ["5 days left this week · new batch Monday", "Logged Starbucks £32.00 [KEEPER]", "撤回去了 · 星巴克 £4.60 的小票回来了",
                  "改金额 星巴克 £32.00 → £23.00", "Nov · Day 24 · closed 21 days · 21 seals"] {
            let atoms = STFold.atoms(s)
            var out = ""
            for (i, a) in atoms.enumerated() { out += a.text + (i < atoms.count - 1 && a.gapAfter ? " " : "") }
            #expect(out == s)
        }
    }

    @Test func hyphenatedWordIsOneAtom() {
        // D1 Q13：连字符不算断点（89 英「late-night」）
        let atoms = STFold.atoms("Your late-night check")
        #expect(atoms.map(\.text) == ["Your", "late-night", "check"])
    }

    @Test func fullWidthPunctuationAfterAnAmountStillCountsAsAnAmount() {
        // 80 中「…一共 £1,671.99。」：句末的「。」粘在金额上，金额还是金额（末行只剩它就是孤字）
        #expect(STFold.classify("£1,671.99。") == .amount)
        #expect(STFold.classify("24，") == .amount)
        #expect(STFold.classify("£4.60」") == .amount)
    }

    @Test func detectsInnerHyphens() {
        #expect(STFold.hasInnerHyphen("late-night"))
        #expect(STFold.hasInnerHyphen("auto-save"))
        #expect(STFold.hasInnerHyphen("2026-12-04"))
        #expect(!STFold.hasInnerHyphen("-5"))
        #expect(!STFold.hasInnerHyphen("end-"))
        #expect(!STFold.hasInnerHyphen("a - b"))
        #expect(!STFold.hasInnerHyphen("Which day does a receipt count for"))
    }

    @Test func classifiesKinds() {
        #expect(STFold.classify("£32.00") == .amount)
        #expect(STFold.classify("£4.60") == .amount)
        #expect(STFold.classify("24") == .amount)
        #expect(STFold.classify("1,200") == .amount)
        #expect(STFold.classify("2027.01.14") == .amount)
        #expect(STFold.classify("left") == .word(letters: 4))
        #expect(STFold.classify("Starbucks") == .word(letters: 9))
        #expect(STFold.classify("goat.") == .word(letters: 4))
        #expect(STFold.classify("→") == .other)
        #expect(STFold.isOrphan(.cjk))
        #expect(STFold.isOrphan(.amount))
        #expect(STFold.isOrphan(.word(letters: 6)))
        #expect(!STFold.isOrphan(.word(letters: 7)))
        #expect(!STFold.isOrphan(.other))
    }

    @Test func closingPunctuationSticksToThePreviousCharacter() {
        let atoms = STFold.atoms("撤回去了。")
        #expect(atoms.map(\.text) == ["撤", "回", "去", "了。"])
        #expect(atoms.last?.kind == .cjk)
    }

    // MARK: W1：只在「 · 」处断

    // 页头小字那一格的左段：375 宽屏 ≈ 217，393 宽屏 ≈ 235（页内容宽 297 / 315 − 右边章数块和间距约 80）
    @Test(arguments: [217.0, 235.0])
    func w1BreaksOnlyAtDots(_ avail: Double) {
        let en = rows("5 days left this week · new batch Monday", in: CGFloat(avail))
        #expect(en == ["5 days left this week ·", "new batch Monday"])
        let ledger = rows("Nov · Day 24 · closed 21 days · 21 seals", in: CGFloat(avail))
        #expect(ledger == ["Nov · Day 24 · closed 21 days ·", "21 seals"])
    }

    @Test(arguments: [217.0, 235.0])
    func w1KeepsASegmentTogether(_ avail: Double) {
        // 「£318 / 1,200」「31 / 31」「保到 2027.01.14」「auto 2」都是一段：哪怕一行里还剩地方，也不在段里面断 ——
        // 每一处换行都落在「·」后面（每一段自己都比一行窄，不用退路）
        let s = "Left £318 / 1,200 · 31 / 31 · auto 2 · 保到 2027.01.14"
        let atoms = STFold.atoms(s)
        let ws = widths(atoms)
        let f = STFold.flow(atoms: atoms, widths: ws, space: space, maxWidth: CGFloat(avail))
        #expect(f.ranges.count >= 2)
        #expect(f.forced == false)
        for r in f.ranges.dropLast() { #expect(atoms[r.upperBound - 1].text.hasSuffix(" ·")) }
    }

    @Test func w1FitsOnOneLineWhenItFits() {
        #expect(rows("Nov · Day 24", in: 217) == ["Nov · Day 24"])
    }

    // MARK: D1 Q12：一段自己比一行宽

    @Test(arguments: [150.0, 170.0])
    func aSegmentWiderThanTheLineFoldsInsideAndNeverTruncates(_ avail: Double) {
        let s = "a · Starbucks Coffee Company Limited Edition Pass · z"
        let atoms = STFold.atoms(s)
        let ws = widths(atoms)
        let f = STFold.flow(atoms: atoms, widths: ws, space: space, maxWidth: CGFloat(avail))
        #expect(f.forced == false)
        // 每一块恰好出现一次、按原来的顺序
        #expect(f.ranges.flatMap { Array($0) } == Array(0..<atoms.count))
        for r in f.ranges {
            #expect(STFold.lineWidth(r, atoms: atoms, widths: ws, space: space) <= CGFloat(avail) + 0.01)
        }
    }

    @Test func foldedSegmentKeepsW2NoOrphanInsideTheSegment() {
        // 09 英「5 days left this week · new batch Monday」：第一段连「·」比一行（140）还宽，在段里面折；
        // 不许留下「week ·」一个词孤零零一行 —— 把前一个词带下去（D1 Q12「仍守 W2」）
        #expect(rows("5 days left this week · new batch Monday", in: 140)
                == ["5 days left", "this week ·", "new batch Monday"])
    }

    @Test(arguments: [150.0, 170.0])
    func chineseWithoutSpacesBreaksByCharacter(_ avail: Double) {
        let s = "新宿区歌舞伎町一丁目的便利店分店咖啡饮品套餐"
        let r = rows(s, in: CGFloat(avail))
        #expect(r.joined() == s)
        for line in r { #expect(width(line) <= CGFloat(avail) + 0.01) }
        #expect(r.count >= 2)
    }

    @Test func urlBreaksAfterSlashFirstThenAfterDot() {
        let r = rows("see smarttally.bid/privacy now", in: 100)
        #expect(r == ["see", "smarttally.bid/", "privacy now"])
        // 连「smarttally.bid/」都放不下的才在「.」后断
        #expect(rows("smarttally.bid/privacy", in: 80) == ["smarttally.", "bid/privacy"])
    }

    // MARK: W3：整块不拆

    // 「auto-save £300 → Japan flights」：箭头跟着目标名走（174 英）。375 宽屏小条文字宽 ≈ 150，393 ≈ 168
    @Test(arguments: [150.0, 168.0])
    func w3ArrowStaysWithTheName(_ avail: Double) {
        let s = "auto-save £300 → Japan flights"
        #expect(rows(s, blocks: ["→ Japan flights"], in: CGFloat(avail)) == ["auto-save £300", "→ Japan flights"])
    }

    @Test func w3WithoutTheBlockTheArrowCanBeStranded() {
        // 反例：不告诉它哪块是整块，箭头会留在上一行行尾（这正是 W3 要避免的）
        #expect(rows("auto-save £300 → Japan flights", in: 110) == ["auto-save £300 →", "Japan flights"])
        #expect(rows("auto-save £300 → Japan flights", blocks: ["→ Japan flights"], in: 110) == ["auto-save £300", "→ Japan flights"])
    }

    @Test(arguments: [150.0, 168.0])
    func w3ArrowStaysWithTheAmount(_ avail: Double) {
        #expect(rows("改金额 星巴克 £32.00 → £23.00", blocks: ["星巴克", "→ £23.00"], in: CGFloat(avail) * 0.9)
                == ["改金额 星巴克 £32.00", "→ £23.00"])
    }

    // MARK: W2：最后一行不许只剩孤字

    @Test(arguments: [103.0, 108.0])
    func w2ChineseOrphanTakesTheTwoCharactersBeforeIt(_ avail: Double) {
        // 10 个字：9 个字一行放得下（102.96），最后剩一个字「了」
        let s = "一二三四五六七八九了"
        #expect(rows(s, in: CGFloat(avail)) == ["一二三四五六七八九", "了"])
        #expect(rows(s, in: CGFloat(avail), orphans: true) == ["一二三四五六七", "八九了"])
    }

    // 95 中「还了 小王 £100 [我欠] 还剩 £200」：孤的是金额、前面那个词是中文 ⇒ 带「还剩」两个字下去，不把「还剩」拆开
    @Test(arguments: [118.0, 124.0])
    func w2AmountOrphanAfterAChineseWordTakesTheTwoCharactersBeforeIt(_ avail: Double) {
        let s = "还了 小王 £100 还剩 £200"
        #expect(rows(s, in: CGFloat(avail)) == ["还了 小王 £100 还剩", "£200"])
        #expect(rows(s, in: CGFloat(avail), orphans: true) == ["还了 小王 £100", "还剩 £200"])
    }

    // 80 中「10 月 50 镑以上的有 7 张，一共 £1,671.99。」：末行只剩「£1,671.99。」⇒ 带「一共」下去
    @Test(arguments: [150.0, 160.0])
    func w2AmountWithAFullStopOrphanTakesTheTwoCharactersBeforeIt(_ avail: Double) {
        let s = "一二三四五六七八，一共 £1,671.99。"
        #expect(rows(s, in: CGFloat(avail)) == ["一二三四五六七八，一共", "£1,671.99。"])
        #expect(rows(s, in: CGFloat(avail), orphans: true) == ["一二三四五六七八，", "一共 £1,671.99。"])
    }

    @Test func w2OrphanWithPunctuationCountsToo() {
        #expect(rows("一二三四五六七八九了。", in: 103, orphans: true) == ["一二三四五六七", "八九了。"])
    }

    // 中文孤字带「前面两个字」时只数紧挨着的汉字：碰到空格或字母就停（compact-switch 设计 D/answers.md 第 3 节）。
    // 88 中联网同意卡「…给掌柜 AI 定店」：孤的是「店」，它前面紧挨着的汉字只有「定」（再往前隔着空格和字母「AI」）⇒ 只带「定」下去，不拆「掌柜 AI」这个名字。
    // 那张卡这一笔还没接线（下一位写手接 `KeeperCardKVStack`），这里先用单测钉住规矩。
    @Test func w2ChineseOrphanOnlyTakesTheKanjiRightBesideIt() {
        let s = "一二三四五六七八九十，给掌柜 AI 定店"
        #expect(rows(s, in: 200) == ["一二三四五六七八九十，给掌柜 AI 定", "店"])
        // 改前：往前数两块，数到字母块「AI」，排成 ["一二三四五六七八九十，给掌柜", "AI 定店"]（拆了名字）
        #expect(rows(s, in: 200, orphans: true) == ["一二三四五六七八九十，给掌柜 AI", "定店"])
        // 前面两个汉字紧挨着、中间没有空格的照旧带两个（「八九了」那条）
        #expect(rows("一二三四五六七八九了", in: 103, orphans: true) == ["一二三四五六七", "八九了"])
    }

    // 前面第二个汉字和第一个之间隔着空格也不算紧挨着：「掌柜 定店」里「柜」和「定」之间有空格，只带「定」，别把「掌柜」拆成「掌」/「柜 定店」
    @Test func w2ChineseOrphanStopsAtASpaceBetweenTheKanji() {
        let s = "一二三四五六七八九十，给掌柜 定店"
        // 改前：["一二三四五六七八九十，给掌", "柜 定店"]
        #expect(rows(s, in: 186, orphans: true) == ["一二三四五六七八九十，给掌柜", "定店"])
    }

    // 字母紧贴着汉字（没有空格）也是字母：段尾孤字（带「 ·」的串，一段折过）那一种带「前面两个字」同样只数紧挨着的汉字
    @Test func tailOrphanOfAChineseSegmentOnlyTakesTheKanjiRightBesideIt() {
        let s = "一二三四五六七八九十，给掌柜AI定店 · 下一段"
        // 改前：["一二三四五六七八九十，给掌柜", "AI定店 · 下一段"]
        #expect(rows(s, in: 195) == ["一二三四五六七八九十，给掌柜AI", "定店 · 下一段"])
    }

    // 时刻、日期算「一个数」（compact-switch 设计 D/answers.md 2.4）：W2「末行不许只剩一个金额」的「金额」读作一个数。
    @Test func timesAndDatesCountAsANumber() {
        #expect(STFold.classify("10:24.") == .amount)        // 173 英「…Try again after 10:24.」
        #expect(STFold.classify("10:24") == .amount)
        #expect(STFold.classify("9:05,") == .amount)
        #expect(STFold.classify("12.01") == .amount)         // 125 英「…online until 12.01」（本来就是）
        #expect(STFold.classify("22:00–24:00") == .other)    // 带破折号的区间不是一个数
        #expect(STFold.classify("Note:") == .word(letters: 4))
        #expect(STFold.classify("a:1") == .word(letters: 1))
        #expect(STFold.classify(":5") == .other)             // 头上的冒号不算
        #expect(STFold.isOrphan(STFold.classify("10:24.")))
    }

    // 173 英掌柜那句「Couldn't connect just now. Try again after 10:24.」（`KeeperSayText`，已接 STFold、开着 avoidOrphan）：
    // 改前「10:24.」（带冒号）不算数，末行只剩它也不动 ⇒ [「…Try again after」「10:24.」]；改后算一个数 ⇒ 把「after」带下去。
    @Test func aTimeLeftAloneOnTheLastLineTakesTheWordBeforeIt() {
        let s = "Couldn't connect just now. Try again after 10:24."
        #expect(rows(s, in: 280, orphans: true) == ["Couldn't connect just now. Try again", "after 10:24."])
        // 不开 avoidOrphan 的调用方照旧（整句最后一行那一种只看 avoidOrphan）
        #expect(rows(s, in: 280) == ["Couldn't connect just now. Try again after", "10:24."])
    }

    // 125 英「Cancelling ends the offer too; online until 12.01」：日期本来就算数；画它的是设置行小字 `STListRowSmall`（已接 STFold，
    // 但 `avoidOrphan` 没开：小屏第一批那一笔按 DA 点名表 144 / 145 只守 W1），所以末行还是只剩「12.01」。规矩本身（开 avoidOrphan 时）：
    @Test func aDateLeftAloneOnTheLastLineTakesTheWordBeforeIt() {
        let s = "Cancelling ends the offer too; online until 12.01"
        #expect(rows(s, in: 290) == ["Cancelling ends the offer too; online until", "12.01"])
        #expect(rows(s, in: 290, orphans: true) == ["Cancelling ends the offer too; online", "until 12.01"])
    }

    // 93 / 94 英用户那句「…I owe him 24」：末行「him 24」（只在 393 上出）
    @Test(arguments: [200.0, 215.0])
    func w2AmountOrphanTakesTheWordBeforeIt(_ avail: Double) {
        let s = "Please tell Sam that I owe him 24"
        #expect(rows(s, in: CGFloat(avail)) == ["Please tell Sam that I owe him", "24"])
        #expect(rows(s, in: CGFloat(avail), orphans: true) == ["Please tell Sam that I owe", "him 24"])
    }

    @Test(arguments: [215.0, 225.0])
    func w2ShortEnglishWordOrphan(_ avail: Double) {
        // 43 英「to goat」那一类：最后一个 ≤ 6 个字母的词
        let s = "Please remind me tomorrow about rent"
        #expect(rows(s, in: CGFloat(avail)) == ["Please remind me tomorrow about", "rent"])
        #expect(rows(s, in: CGFloat(avail), orphans: true) == ["Please remind me tomorrow", "about rent"])
    }

    @Test func w2LongWordIsNotAnOrphan() {
        // 末行只剩一个 ≥ 7 个字母的词不算孤字，不动
        let s = "Please tell Sam that I owe him Starbucks"
        let plain = rows(s, in: 215)
        let fixed = rows(s, in: 215, orphans: true)
        #expect(fixed == plain)
    }

    @Test func w2LeavesTwoWordLinesAlone() {
        let s = "Please tell Sam that I owe him 24 pounds"
        #expect(rows(s, in: 215, orphans: true) == rows(s, in: 215))
    }

    // MARK: W2：段尾孤字（一段在段里折过，它自己落在下一行行首的那一截只剩孤字，后面还接着别的段）

    /// 没带孤字之前的样子（贪心排行）：段尾孤字这一条加上之前，`flow` 对这些串就是它。
    private func greedyRows(_ text: String, blocks: [String] = [], in maxWidth: CGFloat) -> [String] {
        let atoms = STFold.atoms(text, blocks: blocks)
        let g = STFold.greedy(atoms: atoms, widths: widths(atoms), space: space, maxWidth: maxWidth, maxLevel: 3, from: 0)
        return g.ranges.map { r in
            r.map { i in atoms[i].text + (i < r.upperBound - 1 && atoms[i].gapAfter ? " " : "") }.joined()
        }
    }

    // 27 英「…, so the Keeper asks on the day · next 12.24」：第一段比一行宽、在段里折了，落在第二行行首的那一截只剩「day ·」（一个 ≤ 6 个字母的词），后面接着「next 12.24」。
    // 改前：「day ·」不算整行孤字（那一行还有后面的段），留着；改后：把「the」带下去，「the day · next 12.24」一行放得下（和原来一样三行不变）。
    @Test func tailOrphanOfAFoldedSegmentTakesTheWordBeforeIt() {
        let s = "varies, so the Keeper asks on the day · next 12.24"
        #expect(greedyRows(s, in: 230) == ["varies, so the Keeper asks on the", "day · next 12.24"])
        #expect(rows(s, in: 230) == ["varies, so the Keeper asks on", "the day · next 12.24"])
        // avoidOrphan 开没开都管（和整行孤字的段内折行一个口径）
        #expect(rows(s, in: 230, orphans: true) == ["varies, so the Keeper asks on", "the day · next 12.24"])
    }

    // 53 英「Tap a sign, or tell the Keeper "Starbucks 32" · +1 stamp」：段尾是「32" ·」（一个数）
    @Test func tailOrphanThatIsANumberTakesTheWordBeforeIt() {
        let s = "Tap a sign, or tell the Keeper \"Starbucks 32\" · +1 stamp"
        #expect(greedyRows(s, in: 280) == ["Tap a sign, or tell the Keeper \"Starbucks", "32\" · +1 stamp"])
        #expect(rows(s, in: 280) == ["Tap a sign, or tell the Keeper", "\"Starbucks 32\" · +1 stamp"])
    }

    // 58 英「…the Keeper takes you straight there next time · edit under Settings → Keeper's rules」：
    // 改前第二行「time · edit under Settings → Keeper's rules」；改后「next」带下去，「next time · edit…」一行放不下 ⇒ 后面那一段另起一行（W1 允许，多一行）。
    @Test func tailOrphanWhoseFollowingSegmentsNoLongerFitStartsANewLine() {
        let s = "the Keeper takes you straight there next time · edit under Settings → Keeper's rules"
        #expect(greedyRows(s, in: 290) == ["the Keeper takes you straight there next", "time · edit under Settings → Keeper's rules"])
        #expect(rows(s, in: 290) == ["the Keeper takes you straight there", "next time ·", "edit under Settings → Keeper's rules"])
    }

    // 后面那几行是重排出来的：另起一行以后，那一行从头起接着往下贪心排，后面一段放得下的就补上来（不是只把「next time ·」拆出去、剩下的行原样留着）
    @Test func afterTheFollowingSegmentsStartANewLineTheRestIsLaidOutAgain() {
        let s = "the Keeper takes you straight there next time · edit under Settings → Keeper's · yours now"
        #expect(greedyRows(s, in: 290) == ["the Keeper takes you straight there next", "time · edit under Settings → Keeper's ·", "yours now"])
        #expect(rows(s, in: 290) == ["the Keeper takes you straight there", "next time ·", "edit under Settings → Keeper's · yours now"])
    }

    // 整句（没有「 · 」）不走这一条（没有带着「 ·」的段尾）：行为不变
    @Test func tailOrphanDoesNotTouchASentenceWithoutDots() {
        let s = "Please tell Sam that I owe him 24"
        #expect(rows(s, in: 215) == greedyRows(s, in: 215))
    }

    // 带下去 / 另起一行 / 重排以后：每一块恰好出现一次、按原来的顺序，层级表和行数对得上，没硬放的行都不超宽（扫一串宽）
    @Test func tailOrphanKeepsEveryAtomExactlyOnceInOrderAcrossManyWidths() {
        for s in ["varies, so the Keeper asks on the day · next 12.24",
                  "the Keeper takes you straight there next time · edit under Settings → Keeper's rules · yours",
                  "the Keeper takes you straight there next time · edit under Settings → Keeper's · yours now",
                  "Tap a sign, or tell the Keeper \"Starbucks 32\" · +1 stamp",
                  "一二三四五六七八九十 · 下一段 · 再下一段文字比较长一点点 · 好"] {
            let atoms = STFold.atoms(s)
            let ws = widths(atoms)
            var avail: CGFloat = 60
            while avail < 340 {
                for orphans in [false, true] {
                    let f = STFold.flow(atoms: atoms, widths: ws, space: space, maxWidth: avail, avoidOrphan: orphans)
                    #expect(f.ranges.flatMap { Array($0) } == Array(0..<atoms.count))
                    #expect(f.levels.count == f.ranges.count - 1)
                    if !f.forced {
                        for r in f.ranges { #expect(STFold.lineWidth(r, atoms: atoms, widths: ws, space: space) <= avail + 0.01) }
                    }
                }
                avail += 3.7
            }
        }
    }

    // MARK: 页头小字「放得下」按两行量（D1 Q5）

    @Test func narrowestTwoLineWidth() {
        let atoms = STFold.atoms("5 days left this week · new batch Monday")
        let ws = widths(atoms)
        let one = STFold.lineWidth(0..<atoms.count, atoms: atoms, widths: ws, space: space)
        let two = STFold.narrowest(atoms: atoms, widths: ws, space: space, maxLines: 2)
        // 第一行「5 days left this week ·」= 23 个字符，第二行「new batch Monday」= 16 个字符
        #expect(abs((two ?? 0) - width("5 days left this week ·")) < 0.05)
        #expect(one > (two ?? 0))
        let long = STFold.atoms("aaaa · bbbb cccc dddd")
        let lw = widths(long)
        #expect((STFold.narrowest(atoms: long, widths: lw, space: space, maxLines: 2) ?? 0) < STFold.lineWidth(0..<long.count, atoms: long, widths: lw, space: space))
    }

    @Test func narrowestIsNilWhenASegmentCannotBreakAnyWhereElse() {
        // 只在级别 0 处断：一整段（只有退路）比一行宽时排不进
        let atoms = STFold.atoms("aaaa · bbbbbbbb cccccccc")
        let ws = widths(atoms)
        let two = STFold.narrowest(atoms: atoms, widths: ws, space: space, maxLines: 2)
        // 两行 = 「aaaa ·」+「bbbbbbbb cccccccc」，最窄 = 第二段的宽
        #expect(abs((two ?? 0) - width("bbbbbbbb cccccccc")) < 0.05)
    }

    // MARK: 排版（SwiftUI 实际量的宽）

    private let style = STType.mono(11, lh: 1.4, em: 0)

    private func size(_ text: String, width: CGFloat?) -> CGSize {
        let view = STFoldText(text, style: style, naturalWrap: false, original: Text(verbatim: text).stType(style).lineLimit(1).truncationMode(.tail))
            .foregroundStyle(ST.Color.ink2)
            .environment(\.stNarrow, true)
        let host = UIHostingController(rootView: view)
        let w = width ?? 10_000
        return host.sizeThatFits(in: CGSize(width: w, height: 10_000))
    }

    @Test func fitsOnOneLineKeepsTheOriginalSize() {
        let s = "5 days left this week · new batch Monday"
        let one = size(s, width: nil)
        #expect(one.height < 20)
        // 一行放得下的宽：高 = 一行
        #expect(size(s, width: one.width + 1).height == one.height)
    }

    @Test func foldsIntoTwoLinesAtTheDotWhenOneLineDoesNotFit() {
        let s = "5 days left this week · new batch Monday"
        let one = size(s, width: nil)
        // 窄屏：比一行窄 40 点 = 折成两行（页头高一行 15.4 = 11 × 1.4）；整段的高 = 系统自己排的两行 `Text`（两行向上取整一次，不是单行高 × 2）
        let folded = size(s, width: one.width - 40)
        #expect(abs(folded.height - naturalHeight(style, lines: 2)) < 0.01)
        #expect(folded.width <= one.width - 40 + 0.5)
    }

    @Test func labelIsTheOriginalSentence() {
        let s = "5 days left this week · new batch Monday"
        let t = STFoldText(s, style: style, original: Text(verbatim: s).stType(style))
        #expect(t.label == s)
    }

    // MARK: 原视图自己折出来的样子合不合规矩（`keepsNaturalWrap`，假的量法：每个字 6.6、一个词距 6.6、「·」6.6）

    /// whenSplit = true：连字符按系统实际断不断来判（`Hyphen.whenSplit`，量前缀宽的闭包 = 假的量法）；false = 旧判法。
    private func keeps(_ text: String, blocks: [String] = [], in w: CGFloat, orphans: Bool = false, measured: Int? = nil,
                       measuredWidth: CGFloat? = nil, whenSplit: Bool = false) -> Bool {
        let atoms = STFold.atoms(text, blocks: blocks)
        let cuts: [[CGFloat]]? = whenSplit ? STFold.hyphenCuts(atoms: atoms) { width($0) } : nil
        return STFold.keepsNaturalWrap(atoms: atoms, widths: widths(atoms), space: space, dotWidth: width("·"),
                                       maxWidth: w, avoidOrphan: orphans, measuredLines: measured, measuredWidth: measuredWidth,
                                       hyphenCuts: cuts)
    }

    @Test func plainSentenceThatWrapsByItselfKeepsTheOriginal() {
        // 没有「 · 」、没有整块、没开 avoidOrphan：系统怎么折都合规（贪心折行和按规矩排的一样），不接管
        for w in [150.0, 180.0, 215.0, 240.0] {
            #expect(keeps("Please remind me tomorrow about rent", in: CGFloat(w)))
            #expect(keeps("转账给星巴克咖啡店的三十二块钱已经到账了", in: CGFloat(w)))
        }
    }

    @Test func orphanOnTheLastLineTakesOverOnlyWhenAvoidOrphanIsOn() {
        // 「…about / rent」：末行只剩一个 ≤ 6 个字母的词；开了 avoidOrphan 才算违规
        let s = "Please remind me tomorrow about rent"
        #expect(keeps(s, in: 215))
        #expect(!keeps(s, in: 215, orphans: true))
        // 末行不是孤字、或孤字带不下去（带下去那一行放不下）：不接管
        #expect(keeps("Please tell Sam that I owe him Starbucks", in: 215, orphans: true))
        #expect(keeps("Please tell Sam that I owe him 24 pounds", in: 215, orphans: true))
    }

    @Test func chineseOrphanTakesOverOnlyWhenAvoidOrphanIsOn() {
        let s = "一二三四五六七八九了"
        #expect(keeps(s, in: 108))
        #expect(!keeps(s, in: 108, orphans: true))
    }

    // 小屏第二轮收口 W9：207 中文第 5 步警告，可用宽 285、前 19 块恰好 284.84（只剩 0.16 的余量）：模拟在 ±0.75 里的一个宽（284.25）上翻到「错」放不下，成了「合规」，
    // 原来「有一个宽合规就保留原视图」，系统实际把「错」放在第一行、「的。」落到末行。现在拿系统量出来的最宽一行当裁判：和模拟的最宽一行对不上的宽不作数。
    @Test func measuredWidthSettlesAnUncertainJudgement() {
        // 10 个汉字（每个 11.44）：可用宽 103.12 时 9 个字恰好放得下（102.96，余量 0.16），末行孤一个字
        let s = "一二三四五六七八九了"
        let w: CGFloat = 103.12
        // 不知道系统量出来的宽：照旧，在 −0.75 的宽（只放得下 8 个字、末行两个字）里合规 ⇒ 保留原视图
        #expect(keeps(s, in: w, orphans: true))
        // 系统实际排出来的最宽一行是 9 个字的宽 102.96（量出来向上取整到像素，多 ≤ 0.5）：−0.75 那个宽被否掉，剩下的宽里孤字违规 ⇒ 接管
        #expect(!keeps(s, in: w, orphans: true, measuredWidth: 102.96))
        #expect(!keeps(s, in: w, orphans: true, measuredWidth: 103.0))
        // 系统实际只放了 8 个字（91.52）：−0.75 的宽对得上、合规 ⇒ 保留原视图
        #expect(keeps(s, in: w, orphans: true, measuredWidth: 91.52))
        // 三个宽都对不上（例：原视图自己撑满提议宽、报的就是提议宽 103.12 以外的数）：照旧三个宽都算
        #expect(keeps(s, in: w, orphans: true, measuredWidth: 40))
        // 不开 avoidOrphan：孤字不算违规，量出来的宽不影响
        #expect(keeps(s, in: w, measuredWidth: 102.96))
    }

    @Test func widestLineOfASimulatedWrapIsTheWidestLine() {
        let atoms = STFold.atoms("一二三四五六七八九了")
        let (ps, _) = STFold.pieces(atoms: atoms, widths: widths(atoms), space: space, dotWidth: width("·"))
        #expect(abs(STFold.widestLine([0, 9], ps, space: space) - 9 * 11.44) < 0.001)
        #expect(abs(STFold.widestLine([0, 5], ps, space: space) - 5 * 11.44) < 0.001)
        #expect(abs(STFold.widestLine([0], ps, space: space) - 10 * 11.44) < 0.001)
    }

    @Test func breakingInsideASegmentTakesOver() {
        // 系统在「cccc dddd」中间断（一行还塞得下 cccc dddd），W1 要的是只在「 · 」后断
        let s = "aaaa bbbb · cccc dddd eeee"
        #expect(!keeps(s, in: 150))
        // 每一处断都落在「·」后面：系统折出来的就合规
        #expect(keeps("aaaa bbbb · cccc dddd eeee", in: 100))
    }

    @Test func breakingBeforeTheDotTakesOver() {
        // 「aaaa bbbb」放得下、「aaaa bbbb ·」放不下：系统会让「·」开头一行，W1 要「·」留在上一行行尾
        #expect(!keeps("aaaa bbbb · cccc dddd", in: 66))
    }

    @Test func splittingABlockTakesOver() {
        // W3：「→ Japan flights」整块不拆
        let s = "save £300 → Japan flights"
        #expect(!keeps(s, blocks: ["→ Japan flights"], in: 110))
        #expect(keeps(s, in: 110))
    }

    // 89 英「Which day does a late-night receipt count for」：系统会在连字符后面断（「late-」/「night」），模拟不出来 ⇒ 带连字符的词放不下一行就接管，
    // 接管排出来的行里「late-night」整块、不在连字符后断（D1 Q13）
    @Test func aHyphenatedWordTakesOverAndStaysWhole() {
        let s = "Which day does a late-night receipt count for"
        for w in [150.0, 180.0, 215.0, 240.0] {
            #expect(!keeps(s, in: CGFloat(w), orphans: true))
            let lines = rows(s, in: CGFloat(w), orphans: true)
            #expect(lines.joined(separator: " ").contains("late-night"))
            #expect(lines.allSatisfy { !$0.hasSuffix("late-") })
        }
        // 没有连字符的整句不受影响
        #expect(keeps("Which day does a night receipt count for", in: 215))
    }

    // MARK: 连字符按系统实际断不断来判（`hyphenCuts` / `Hyphen.whenSplit`；默认 `.always` = 上面那条旧判法，一字不动）

    @Test func hyphenCutsArePrefixWidthsUpToEachInnerHyphen() {
        let atoms = STFold.atoms("Which day does a late-night receipt count for")
        let cuts = STFold.hyphenCuts(atoms: atoms) { width($0) }
        #expect(cuts.count == atoms.count)
        #expect(cuts[4] == [width("late-")])
        #expect(cuts.enumerated().allSatisfy { $0.offset == 4 || $0.element.isEmpty })
        // 两个连字符 / 数字之间的连字符 / 行首、行尾、前后有空格的「-」不算
        let more = STFold.atoms("a-b-c 2026-12 -5 end- x - y")
        let moreCuts = STFold.hyphenCuts(atoms: more) { width($0) }
        #expect(more.map(\.text) == ["a-b-c", "2026-12", "-5", "end-", "x", "-", "y"])
        #expect(moreCuts == [[width("a-"), width("a-b-")], [width("2026-")], [], [], [], [], []])
        // 判据同 `hasInnerHyphen`
        for s in ["late-night", "auto-save", "2026-12-04", "-5", "end-", "Which day does a receipt count for", "no-spend day", "built-in"] {
            let one = STFold.hyphenCuts(atoms: STFold.atoms(s)) { width($0) }
            #expect(one.contains { !$0.isEmpty } == STFold.hasInnerHyphen(s))
        }
    }

    @Test func piecesSplitAHyphenatedBlockOnlyWhenGivenCuts() {
        let atoms = STFold.atoms("Which day does a late-night receipt count for")
        let ws = widths(atoms)
        let dot = width("·")
        let plain = STFold.pieces(atoms: atoms, widths: ws, space: space, dotWidth: dot)
        let cuts = STFold.hyphenCuts(atoms: atoms) { width($0) }
        let split = STFold.pieces(atoms: atoms, widths: ws, space: space, dotWidth: dot, hyphenCuts: cuts)
        #expect(plain.pieces.count == atoms.count)
        #expect(plain.first == Array(0..<atoms.count))
        // 「late-night」拆成「late-」「night」：前一片后面能断、不带空格；后一片接着原来那一块的空格 / 断点
        #expect(split.pieces.count == atoms.count + 1)
        #expect(split.first == [0, 1, 2, 3, 4, 6, 7, 8])
        let late = split.pieces[4], night = split.pieces[5]
        #expect(abs(late.width - width("late-")) < 1e-9)
        #expect(abs(night.width - width("night")) < 1e-9)
        #expect(!late.gapAfter && late.breakAfter)
        #expect(night.gapAfter == plain.pieces[4].gapAfter && night.breakAfter == plain.pieces[4].breakAfter)
        // 没连字符的块一模一样；空数组 = 不给 = 旧的
        #expect(Array(split.pieces[0..<4]) == Array(plain.pieces[0..<4]))
        #expect(Array(split.pieces[6...]) == Array(plain.pieces[5...]))
        let empty = STFold.pieces(atoms: atoms, widths: ws, space: space, dotWidth: dot, hyphenCuts: [])
        #expect(empty.pieces == plain.pieces && empty.first == plain.first)
    }

    @Test func whenSplitTakesOverOnlyWhenTheSystemBreaksAtTheHyphen() {
        let s = "Which day does a late-night receipt count for"
        // 150：「…a late-」排到 145.2 放得下、「late-night」整个放不下（178.2）：系统会在连字符处断（「late-」/「night」）⇒ 违规，接管
        #expect(!keeps(s, in: 150, whenSplit: true))
        #expect(!keeps(s, in: 150))
        // 180：「late-night」整个在第一行（178.2），系统没在连字符处断、折得合规 ⇒ 留原视图；旧判法（带连字符又放不下一行）仍一律接管
        #expect(keeps(s, in: 180, whenSplit: true))
        #expect(!keeps(s, in: 180))
        // 215 / 240（开 avoidOrphan）同样：连字符词整个在行里
        for w in [215.0, 240.0] {
            #expect(keeps(s, in: CGFloat(w), orphans: true, whenSplit: true))
            #expect(!keeps(s, in: CGFloat(w), orphans: true))
        }
        // 量出来的行数照常参与：模拟 2 行，系统 2 行 → 留；系统 3 行（句尾隐形字被挤下去）→ 接管
        #expect(keeps(s, in: 180, measured: 2, whenSplit: true))
        #expect(!keeps(s, in: 180, measured: 3, whenSplit: true))
    }

    @Test func whenSplitStillCatchesAnOrphanAroundTheHyphenatedWord() {
        // 「…even on a no-spend」/「day」型：连字符词整个在第一行，末行只剩孤词 ⇒ 开了 avoidOrphan 仍违规（孤词那条照旧判）
        let s = "Close up at night = one seal even on a no-spend day"
        let atoms = STFold.atoms(s)
        let ws = widths(atoms)
        let lastIndex = atoms.count - 1
        let beforeDay: CGFloat = STFold.lineWidth(0..<lastIndex, atoms: atoms, widths: ws, space: space)
        let w: CGFloat = beforeDay + 0.5       // 前面所有词放得下一行、再加「day」放不下
        #expect(!keeps(s, in: w, orphans: true, whenSplit: true))
        #expect(keeps(s, in: w, whenSplit: true))
    }

    @Test func whenSplitChangesNothingForASentenceWithoutHyphens() {
        // 没有连字符的整句：两种判法一模一样（`hyphenCuts` 给了、但没有一块带连字符）
        for s in ["Please remind me tomorrow about rent", "Please tell Sam that I owe him Starbucks", "转账给星巴克咖啡店的三十二块钱已经到账了",
                  "Which day does a night receipt count for", "save £300 → Japan flights"] {
            for w in stride(from: 100.0, through: 260.0, by: 7.0) {
                for orphans in [false, true] {
                    #expect(keeps(s, in: CGFloat(w), orphans: orphans, whenSplit: true) == keeps(s, in: CGFloat(w), orphans: orphans))
                }
            }
        }
    }

    @Test func aTokenWiderThanTheLineTakesOver() {
        // 网址 / 超长的串：系统会一个字一个字地断，D1 Q12 要的是在「/」后断
        #expect(!keeps("see smarttally.bid/privacy now", in: 80))
    }

    @Test func theBoundaryIsNotJudged() {
        // 「aaaa bbbb · cccc」整行 = 105.6：刚好放得下时系统把「cccc」留在第一行（断在「cccc」和「dddd」之间 = 违规），
        // 宽少 0.5 就只能断在「·」后（合规）。这一格里判不准 ⇒ 保留原视图；宽出去 1 点以上才算违规
        let s = "aaaa bbbb · cccc dddd"
        #expect(keeps(s, in: 105.6))
        #expect(!keeps(s, in: 107))
        #expect(!keeps(s, in: 120))
    }

    @Test func measuredLineCountOverrulesTheSimulation() {
        let s = "Please remind me tomorrow about rent"
        // 模拟 2 行：系统量出来也是 2 行 / 1 行 → 信模拟（合规，保留）；系统多一行（句尾隐形字被挤下去）→ 接管
        #expect(keeps(s, in: 215, measured: 2))
        #expect(keeps(s, in: 215, measured: 1))
        #expect(!keeps(s, in: 215, measured: 3))
    }

    // 393 上 93 / 94 / 189 英：整句只比可用宽多不到 0.75（285.30 对 285、249.28 对 249），+0.75 的宽上整句一行放得下，「模拟 = 按规矩排」恒等，
    // 原来把系统实际折成两行、末行孤字的句子判成了合规。现在知道系统几行时，行数对不上的宽不作数。
    // 假的量法：「Please remind me tomorrow about rent」36 个字 × 6.6 = 237.6，可用宽 237.2（237.95 里放得下一行，237.2 / 236.45 里是两行）。
    @Test func aCandidateWidthWhoseLineCountDisagreesWithTheSystemDoesNotCount() {
        let s = "Please remind me tomorrow about rent"
        let w: CGFloat = 237.2
        // 系统实际两行、末行「rent」孤字、开了 avoidOrphan：违规，接管（改前 +0.75 的宽上一行 = 按规矩排的一行，判成合规）
        #expect(!keeps(s, in: w, orphans: true, measured: 2))
        // 系统报的最宽一行是整句（237.2）、是第一行（204.6）、第一行带行尾那个空格（211.2）、不知道：都一样
        #expect(!keeps(s, in: w, orphans: true, measured: 2, measuredWidth: 237.2))
        #expect(!keeps(s, in: w, orphans: true, measured: 2, measuredWidth: 204.6))
        #expect(!keeps(s, in: w, orphans: true, measured: 2, measuredWidth: 211.2))
        #expect(!keeps(s, in: w, orphans: true, measured: 2, measuredWidth: nil))
        // 对照：不开 avoidOrphan，孤字不算违规，照旧合规
        #expect(keeps(s, in: w, measured: 2))
        // 对照：不知道系统几行，照旧三个宽都算（+0.75 的宽一行恒等 ⇒ 合规）
        #expect(keeps(s, in: w, orphans: true))
        // 对照：整句放得下一行时（系统一行）不走这一支
        #expect(keeps(s, in: 237.95, orphans: true, measured: 1))
    }

    @Test func aChineseSentenceThatOverflowsByAFractionTakesOverToo() {
        // 10 个汉字 × 11.44 = 114.4，可用宽 114.0：系统两行（9 + 1），末行孤字
        let s = "一二三四五六七八九了"
        #expect(!keeps(s, in: 114.0, orphans: true, measured: 2))
        #expect(!keeps(s, in: 114.0, orphans: true, measured: 2, measuredWidth: 102.96))
        #expect(keeps(s, in: 114.0, orphans: true))
    }

    @Test func fitsInOneLineKeepsTheOriginal() {
        #expect(keeps("Nov · Day 24", in: 217))
        #expect(keeps("aaaa", in: 10))
    }

    // MARK: 行首不放收尾标点（接管时中文照这个排）

    @Test func closingPunctuationNeverStartsALine() {
        for p in ["，", "。", "、", "；", "：", "！", "？", "）", "」", "』", "》", "】"] as [String] {
            let s = "一二三四五六七八\(p)九十"
            let atoms = STFold.atoms(s)
            #expect(atoms.map(\.text).joined() == s)
            for avail in stride(from: 40.0, through: 120.0, by: 3.0) {
                let f = STFold.flow(atoms: atoms, widths: widths(atoms), space: space, maxWidth: CGFloat(avail), avoidOrphan: true)
                for r in f.ranges {
                    let first = atoms[r.lowerBound].text.first
                    let ok = first.map { !STFold.closePunct.contains($0) } ?? true
                    #expect(ok, "行首不放收尾标点")
                }
            }
        }
    }

    @Test func openingPunctuationNeverEndsALine() {
        let atoms = STFold.atoms("一二三四《记账》五六")
        #expect(atoms.map(\.text) == ["一", "二", "三", "四", "《记", "账》", "五", "六"])
        for avail in stride(from: 40.0, through: 120.0, by: 3.0) {
            let f = STFold.flow(atoms: atoms, widths: widths(atoms), space: space, maxWidth: CGFloat(avail))
            for r in f.ranges {
                let last = atoms[r.upperBound - 1].text.last
                let ok = last.map { !STFold.openPunct.contains($0) } ?? true
                #expect(ok, "行尾不放开头标点")
            }
        }
    }

    // MARK: 排版（SwiftUI 实际量的宽）：合规留原视图、违规接管

    /// 原视图带一个撑高的壳（`minHeight: 100`）：留下来的是原视图 ⇔ 量出来的高 = 100。
    private func sizeWithMarker(_ text: String, width: CGFloat, avoidOrphan: Bool = false, hyphen: STFold.Hyphen = .always) -> CGSize {
        let view = STFoldText(text, style: style, avoidOrphan: avoidOrphan, hyphen: hyphen,
                              original: Text(verbatim: text).stType(style).frame(minHeight: 100, alignment: .top))
            .foregroundStyle(ST.Color.ink2)
            .environment(\.stNarrow, true)      // 这里钉的是窄屏判法；宽屏判法（505）在 `WideFoldTests` / 下面的 `wide…` 几条
        let host = UIHostingController(rootView: view)
        return host.sizeThatFits(in: CGSize(width: width, height: 10_000))
    }

    private func ideal(_ s: String) -> CGFloat {
        let host = UIHostingController(rootView: Text(verbatim: s).stType(style).fixedSize())
        return host.sizeThatFits(in: CGSize(width: 10_000, height: 10_000)).width
    }

    @Test func compliantWrapKeepsTheOriginalView() {
        // 没有「 · 」的整句，一行放不下：系统怎么折都合规 ⇒ 还是原视图（高 = 撑高的 100）
        let s = "aaaa bbbb cccc dddd eeee ffff"
        let w = ideal("aaaa bbbb cccc dddd") + 3
        #expect(sizeWithMarker(s, width: w).height == 100)
    }

    @Test func hyphenWhenSplitLooksAtWhereTheSystemReallyBreaks() {
        // 真字体、UIHostingController：`STFoldText(hyphen:)` 一路传到判系统折法的那一处。默认 `.always` = 旧判法一字不动
        let s = "aaaa bbbb cc-dd eeee ffff"
        // 第一行放得下「aaaa bbbb cc-dd」、放不下「eeee」：系统没在连字符处断，折得合规
        let whole = ideal("aaaa bbbb cc-dd") + 3
        #expect(sizeWithMarker(s, width: whole).height != 100, "默认（.always）：带连字符放不下一行 = 接管（旧判法）")
        #expect(sizeWithMarker(s, width: whole, hyphen: .always).height != 100)
        #expect(sizeWithMarker(s, width: whole, hyphen: .whenSplit).height == 100, "没在连字符处断 ⇒ 留原视图")
        // 只放得下到「cc-」：系统在连字符处断（「cc-」/「dd eeee ffff」，一共两行；要是系统不在连字符后面断，「cc-dd」会整个挪到第二行、凑成三行）
        let cut = ideal("aaaa bbbb cc-") + 3
        let systemHeight = UIHostingController(rootView: Text(verbatim: s).stType(style)).sizeThatFits(in: CGSize(width: cut, height: 10_000)).height
        #expect(abs(systemHeight - naturalHeight(style, lines: 2)) < 0.01, "系统真的在连字符后面断")
        #expect(sizeWithMarker(s, width: cut, hyphen: .whenSplit).height != 100, "在连字符处断 ⇒ 接管")
        // 一行放得下：两种都是原视图
        #expect(sizeWithMarker(s, width: ideal(s) + 1, hyphen: .whenSplit).height == 100)
        #expect(sizeWithMarker(s, width: ideal(s) + 1).height == 100)
    }

    @Test func dottedStringsNeverKeepTheSystemsOwnWrap() {
        // 小屏第二轮 W8 件 5：带「 · 」的串（W1）一行放不下一律按规矩排，不先看原视图自己折得合不合规。
        // 「aaaa bbbb · cccc dddd」在能排下「aaaa bbbb ·」的宽里，系统自己折成「aaaa bbbb ·」/「cccc dddd」其实也合规 —— 以前留原视图（高 = 撑高的 100），现在接管成两行（一行 15.4）
        let s = "aaaa bbbb · cccc dddd"
        let w = ideal("aaaa bbbb ·") + 3
        let h = sizeWithMarker(s, width: w).height
        #expect(h != 100, "没有留原视图")
        #expect(abs(h - naturalHeight(style, lines: 2)) < 0.01, "两行：「aaaa bbbb ·」/「cccc dddd」")
        // 一行放得下仍是原视图（高 = 撑高的 100）
        #expect(sizeWithMarker(s, width: ideal(s) + 1).height == 100)
    }

    @Test func onlyDottedStringsAreForcedToTakeOver() {
        let dotted = STFoldText("a · b", style: style, original: Text(verbatim: "a · b").stType(style))
        let plain = STFoldText("a b", style: style, original: Text(verbatim: "a b").stType(style))
        let explicit = STFoldText("a b", style: style, naturalWrap: false, original: Text(verbatim: "a b").stType(style))
        #expect(dotted.naturalWrap == false)
        #expect(plain.naturalWrap == true)
        #expect(explicit.naturalWrap == false)
    }

    @Test func violatingWrapTakesOver() {
        // 「aaaa bbbb · cccc dddd」一行塞得下，系统会在「eeee」前才断（断在第二段里面）：违规 ⇒ 接管成三行（一行 15.4）
        let s = "aaaa bbbb · cccc dddd eeee · ffff gggg"
        let w = ideal("aaaa bbbb · cccc dddd") + 1
        let h = sizeWithMarker(s, width: w).height
        #expect(abs(h - naturalHeight(style, lines: 3)) < 0.01)
    }

    // MARK: Atom 的字符范围 + 带亮段的整句（黑块 / 电力条底行折开时每块带自己那段的颜色）

    @Test(arguments: ["Left £318 / 1,200", "6 days to go · per day £53", "£400 to go · at £267 a month · 2 months", "剩 £318 / 1,200", "还有 6 天 · 每天还能 £53",
                      "see smarttally.bid/privacy now"])
    func atomRangesCoverTheOriginalSentence(_ text: String) {
        let chars = Array(text)
        for a in STFold.atoms(text) {
            let slice = String(chars[a.lo..<a.hi]) + (a.dotted ? " ·" : "")
            #expect(slice == a.text)
        }
    }

    @Test func richAtomsCarryTheirOwnBoldRuns() {
        // 「per day £53」的亮段只有「£53」；折开之后「£53」那一块自己带着颜色，别的块不亮
        let text = "6 days to go · per day £53"
        let atoms = STFold.atoms(text)
        let rich = STFoldRich(text, bold: ["£53"], color: .red)
        for a in atoms {
            let attr = rich.attributed(a)
            #expect(String(attr.characters) == a.text)
            let colored = attr.runs.filter { $0.foregroundColor != nil }.map { String(attr.characters[$0.range]) }
            #expect(colored == (a.text == "£53" ? ["£53"] : []))
        }
    }

    @Test func richAtomsCarryTheirOwnBoldFont() {
        // 聊天气泡 / 纸条正文：亮段换字重（font）、颜色可以不换；折开之后每块带着自己那段的字体
        let text = "Done. £53 left this week."
        let atoms = STFold.atoms(text)
        let rich = STFoldRich(text, bold: ["£53 left"], font: .system(size: 12, weight: .black))
        var fonts = 0
        for a in atoms {
            let attr = rich.attributed(a)
            #expect(String(attr.characters) == a.text)
            let withFont = attr.runs.filter { $0.font != nil }.map { String(attr.characters[$0.range]) }
            fonts += withFont.count
            #expect(attr.runs.allSatisfy { $0.foregroundColor == nil })
            #expect(withFont.allSatisfy { ["£53", "left"].contains($0) })
        }
        #expect(fonts == 2)
    }

    @Test func richFromRunsBehavesLikeRichFromWords() {
        let text = "No.0531 · 14:03 · JPY 日元"
        let a = STFoldRich(text, bold: ["JPY 日元"], color: .red)
        let b = STFoldRich(runs: STRich.runs(text, bold: ["JPY 日元"]), color: .red)
        #expect(a.chars == b.chars)
        #expect(a.bold == b.bold)
    }

    @Test func richDottedAtomKeepsTheDotPlain() {
        let text = "£53 left · 6 days"
        let atoms = STFold.atoms(text)
        let rich = STFoldRich(text, bold: ["£53"], color: .red)
        #expect(atoms.contains { $0.text == "£53" })
        let dotted = atoms.first { $0.dotted }
        #expect(dotted?.text == "left ·")
        if let dotted { #expect(rich.attributed(dotted).runs.allSatisfy { $0.foregroundColor == nil }) }
    }

    // 整句里夹着「 · 」又不想按 W1 分段的（掌柜气泡的话）：`splitOnDots: false` 时「 · 」是整句里一个普通的符号，默认（true）照旧
    @Test func splitOnDotsFalseTreatsTheMiddleDotAsAPlainSymbol() {
        let text = "Food shop this month: £388 · 12 visits, last one yesterday at Nando's."
        let dotted = STFold.atoms(text)
        #expect(dotted.contains { $0.dotted })
        let whole = STFold.atoms(text, splitOnDots: false)
        #expect(!whole.contains { $0.dotted })
        #expect(whole.map(\.text) == ["Food", "shop", "this", "month:", "£388", "·", "12", "visits,", "last", "one", "yesterday", "at", "Nando's."])
        #expect(whole.first { $0.text == "·" }?.kind == .other)
        // 默认不变
        #expect(STFold.atoms(text) == STFold.atoms(text, splitOnDots: true))
        // 整句：「 · 」不触发 W1 的一律接管（`naturalWrap` 仍是 true），带「 · 」的串默认照旧一律接管
        func naturalWrap(_ f: STFoldText<Text>) -> Bool { f.naturalWrap }
        #expect(naturalWrap(STFoldText(text, style: .sans(.medium, 13, lh: 1.55), splitOnDots: false, original: Text(verbatim: text))))
        #expect(!naturalWrap(STFoldText(text, style: .sans(.medium, 13, lh: 1.55), original: Text(verbatim: text))))
    }

    // 带亮段的句子判「系统折得合不合规」用的块宽（compact-switch 件 2：72 英气泡）：亮段按 `boldStyle` 分段量、别的按基础字样量；没给 `boldStyle` 的量不准（nil）
    @Test func richAtomWidthMeasuresTheBoldRunsInTheirOwnStyle() {
        let base = STType.sans(.medium, 13, lh: 1.55)
        let bold = STType.sans(.black, 13, lh: 1.55)
        let text = "Done. Keeper offline: it uses the phone."
        let rich = STFoldRich(text, bold: ["Keeper offline"], boldStyle: bold)
        let atoms = STFold.atoms(text)
        for a in atoms {
            let w = rich.width(of: a, base: base)
            #expect(w != nil)
            // 没有亮段的块 = 按基础字样量
            if !["Keeper", "offline:"].contains(a.text) { #expect(abs((w ?? 0) - STMeasure.width(a.text, base)) < 0.001) }
        }
        // 亮段那一块：「Keeper」整块是亮的 = 按亮段字样量，比按基础字样量宽
        let keeper = atoms.first { $0.text == "Keeper" }
        #expect(keeper != nil)
        if let keeper {
            let w = rich.width(of: keeper, base: base) ?? 0
            #expect(abs(w - STMeasure.width("Keeper", bold)) < 0.001)
            #expect(w > STMeasure.width("Keeper", base))
        }
        // 「offline:」= 亮的「offline」+ 不亮的「:」，分段相加
        let offline = atoms.first { $0.text == "offline:" }
        if let offline {
            let w = rich.width(of: offline, base: base) ?? 0
            #expect(abs(w - (STMeasure.width("offline", bold) + STMeasure.width(":", base))) < 0.001)
        }
        // 没给亮段的字样：有亮段的块量不准（nil），没有亮段的块照量
        let unmeasured = STFoldRich(text, bold: ["Keeper offline"])
        #expect(keeper.flatMap { unmeasured.width(of: $0, base: base) } == nil)
        #expect(atoms.first.flatMap { unmeasured.width(of: $0, base: base) } != nil)
    }

    @Test func richAtomWidthOfADottedAtomAddsTheDotPlain() {
        let base = STType.sans(.medium, 12, lh: 1.5)
        let bold = STType.sans(.black, 12, lh: 1.5)
        let text = "39 receipts · newest first"
        let rich = STFoldRich(text, bold: ["39 receipts"], boldStyle: bold)
        let atoms = STFold.atoms(text)
        let dotted = atoms.first { $0.dotted }
        #expect(dotted?.text == "receipts ·")
        if let dotted {
            // 「receipts」亮、行尾的「 ·」不亮
            let w = rich.width(of: dotted, base: base) ?? 0
            #expect(abs(w - (STMeasure.width("receipts", bold) + STMeasure.width(" ·", base))) < 0.001)
        }
    }

    // MARK: 一段一段摆的高 = 系统自己排同样行数的 `Text` 的高（小屏第二轮收口 W9）

    /// `n` 行的 `Text`（「a」用「\n」隔开）在宽 300 里排出来的高。
    private func naturalHeight(_ style: STType, lines n: Int) -> CGFloat {
        let text = Array(repeating: "a", count: n).joined(separator: "\n")
        return UIHostingController(rootView: STRich.plain(text).stType(style).frame(width: 300, alignment: .leading))
            .sizeThatFits(in: CGSize(width: 300, height: 10_000)).height
    }

    @Test func foldedBlockHeightIsWhatTheSystemTextOfTheSameLineCountReports() {
        // 行盒高不是整像素的字样（mono 11 / 1.55 = 17.05、mono 11 / 1.6 = 17.6、sans 13.5 / 1.3 = 17.55）：整段向上取整一次，不是每行各取整再相加
        // （原来按一块单行 `Text` 报的已取整的高 × 行数：17.05 → 17.5，三行 52.5 比系统自己排的 51.5 高 1 点；整像素的字样两种算法一样）
        let scale = UIScreen.main.scale
        for style in [STType.mono(11, lh: 1.55), .mono(11, lh: 1.6), .sans(.black, 13.5, lh: 1.3), .mono(10, lh: 1.6), .mono(10, lh: 1.4), .sans(.bold, 14, lh: 1.3)] {
            let layout = STFoldLayout(atoms: [], space: 0, lineBox: style.lineBox, scale: scale)
            for n in 1...4 {
                let mine = layout.foldHeight(rows: n, STFoldLayout.Cache())
                let system = naturalHeight(style, lines: n)
                #expect(abs(mine - system) < 0.001)
            }
        }
    }

    @Test func foldedHeightNeverRoundsUpToTheNextPixelByFloatNoise() {
        // 106 / 3 在浮点里是 35.333333333333336（比真值大一点点），系统再按「高 ÷ (1 / 像素密度)」向上取整到像素会得 106.00000000000001 → 107 个像素（多 1 像素）：
        // 往下挪半个 ULP。这里按 @2x / @3x 各验一遍（和跑在哪台模拟器上无关）：折行件报的高，按系统那样向上取整到像素，仍是原来的像素数
        for scale in [CGFloat(2), 3] {
            for style in [STType.sans(.black, 13.5, lh: 1.3), .mono(11, lh: 1.55), .mono(11, lh: 1.6), .mono(10, lh: 1.6), .sans(.bold, 14, lh: 1.3)] {
                let layout = STFoldLayout(atoms: [], space: 0, lineBox: style.lineBox, scale: scale)
                for n in 1...6 {
                    let pixels = (CGFloat(n) * style.lineBox * scale - 1e-6).rounded(.up)
                    let h = layout.foldHeight(rows: n, STFoldLayout.Cache())
                    #expect((h / (1 / scale)).rounded(.up) == pixels)
                    #expect(abs(h * scale - pixels) < 0.001)
                }
            }
        }
    }

    @Test func foldHeightWithoutALineBoxIsTheSingleLineHeightTimesRows() {
        var cache = STFoldLayout.Cache()
        cache.lineHeight = 17.5
        #expect(STFoldLayout(atoms: [], space: 0).foldHeight(rows: 3, cache) == 52.5)
        #expect(STFoldLayout(atoms: [], space: 0).rowPitch(cache) == 17.5)
        // 给了行盒高：行距是行盒高本身（没取整）
        #expect(STFoldLayout(atoms: [], space: 0, lineBox: 17.05, scale: 2).rowPitch(cache) == 17.05)
    }

    @Test func lineStackCountsLinesAndRoundsTheWholeHeightOnce() {
        let lb: CGFloat = 17.05                               // mono 11 / 1.55
        // 一段报的高 → 占几行
        #expect(STLineStackLayout.lineCount(height: 17.5, lineBox: lb) == 1)
        #expect(STLineStackLayout.lineCount(height: 34.5, lineBox: lb) == 2)
        #expect(STLineStackLayout.lineCount(height: 51.5, lineBox: lb) == 3)
        #expect(STLineStackLayout.lineCount(height: 0, lineBox: lb) == 1)
        // 四行整段取整一次：@2x 68.5、@3x 68.33…；两段各两行各自取整再相加（34.5 + 34.5 = 69）比它高
        #expect(abs(STLineStackLayout.height(lines: 4, lineBox: lb, scale: 2) - 68.5) < 0.001)
        #expect(abs(STLineStackLayout.height(lines: 4, lineBox: lb, scale: 3) - 205.0 / 3) < 0.001)
        #expect(STLineStackLayout.height(lines: 2, lineBox: lb, scale: 2) * 2 > STLineStackLayout.height(lines: 4, lineBox: lb, scale: 2))
        // 整像素的行盒高：和各自相加一样
        #expect(abs(STLineStackLayout.height(lines: 3, lineBox: 16, scale: 2) - 48) < 0.001)
    }

    // MARK: 505 / 506：宽屏判法的 `keepWhenUnsure`、括号一整块、数 + 量词不拆

    /// 括号里那一组（506 A）：56 英「设本月电力」卡，真字体 mono 10 / 1.6 / .04em、卡内宽 393 = 287、402 = 296、SE = 269。
    private static let powerEN = "Pick a figure for the month (rent and subs excluded) · hold it and the statement gets a HELD seal · miss it and nothing is taken"

    @Test func bracketGroupIsOneBlockOn393And402() {
        let style = STType.mono(10, lh: 1.6, em: 0.04)
        let four = ["Pick a figure for the month", "(rent and subs excluded) ·",
                    "hold it and the statement gets a HELD seal ·", "miss it and nothing is taken"]
        #expect(SmallFoldRows.rows(Self.powerEN, style, in: 287) == four)
        #expect(SmallFoldRows.rows(Self.powerEN, style, in: 296) == four)
        // SE（269）：前两行同；后面「…gets a HELD seal ·」放不下，在段里折
        let se = SmallFoldRows.rows(Self.powerEN, style, in: 269)
        #expect(Array(se.prefix(2)) == Array(four.prefix(2)))
    }

    @Test func bracketGroupAtomsShareAGroupOnlyInsideDottedSegments() {
        let dotted = STFold.atoms("aaaa (bbbb cccc) dddd · eeee")
        #expect(dotted.map(\.text) == ["aaaa", "(bbbb", "cccc)", "dddd ·", "eeee"])
        #expect(dotted.map { $0.group != nil } == [false, true, true, false, false])
        #expect(dotted[1].group == dotted[2].group)
        // 全角括号一样；整句（没有「 · 」）不认
        let cjk = STFold.atoms("先看（不含房租）再说 · 好")
        #expect(cjk.filter { $0.group != nil }.map(\.text) == ["（不", "含", "房", "租）"])
        #expect(STFold.atoms("aaaa (bbbb cccc) dddd").allSatisfy { $0.group == nil })
    }

    @Test func aBracketGroupThatFitsOneLineIsNeverSplit() {
        // 一组「(bbbb cccc dddd eeee) ·」151.8 放得下 160：整块挪到下一行，不在组里断
        let s = "aaaa (bbbb cccc dddd eeee) · ffff"
        #expect(rows(s, in: 160) == ["aaaa", "(bbbb cccc dddd eeee) ·", "ffff"])
    }

    @Test func aBracketGroupWiderThanALineIsSplitAsBefore() {
        // 组自己比一行（100）还宽：照旧段内折
        let s = "aaaa (bbbb cccc dddd eeee) · ffff"
        #expect(rows(s, in: 100) == ["aaaa (bbbb cccc", "dddd eeee) ·", "ffff"])
    }

    @Test func aPlainNumberIsNeverLeftAloneBeforeAHanzi() {
        // 78 中「…；3 张欠条进钱庄。」：「3」后面紧跟汉字（量词），不许单独留在行尾
        let atoms = STFold.atoms("进店 · 3 张欠条进钱庄")
        #expect(atoms.first { $0.text == "3" }?.breakAfter == nil)
        // 币种符号 / 小数点（日期「11.30」、小数「3.5」）/ 时刻不算整数；后面是英文词的也照旧；「1,315 张」的千分位逗号算
        #expect(STFold.isPlainNumber("3") && STFold.isPlainNumber("1,200") && STFold.isPlainNumber("1,315"))
        #expect(!STFold.isPlainNumber("£3") && !STFold.isPlainNumber("3.") && !STFold.isPlainNumber("3.5") && !STFold.isPlainNumber("11.30")
                && !STFold.isPlainNumber("12:30") && !STFold.isPlainNumber(""))
        #expect(STFold.atoms("进店 · £3 张欠条").first { $0.text == "£3" }?.breakAfter == 1)
        #expect(STFold.atoms("in · 3 days").first { $0.text == "3" }?.breakAfter == 1)
        // 108 中「最晚 11.30 取消」：日期后面能断；「共 1,315 张」：整数 + 量词不断
        #expect(STFold.atoms("再等 · 最晚 11.30 取消").first { $0.text == "11.30" }?.breakAfter == 1)
        #expect(STFold.atoms("再等 · 共 1,315 张").first { $0.text == "1,315" }?.breakAfter == nil)
        // 排行：「进店 · 3」放得下（60）、「张」放不下时，「3」跟着「张」一起下去
        let r = rows("进店 · 3 张欠条进钱庄", in: 60)
        #expect(r.first == "进店 ·")
        #expect(r.count > 1 && r[1].hasPrefix("3 张"))
    }

    /// 判不准（宽屏判法 `keepWhenUnsure`）：三种情形都留原视图；窄屏（默认 false）照旧。
    @Test func keepWhenUnsureKeepsTheOriginalInTheThreeUnsureCases() {
        func keeps(_ text: String, blocks: [String] = [], in w: CGFloat, measuredLines: Int? = nil, measuredWidth: CGFloat? = nil,
                   strict: Bool = false, unsure: Bool) -> Bool {
            let atoms = STFold.atoms(text, blocks: blocks)
            return STFold.keepsNaturalWrap(atoms: atoms, widths: widths(atoms), space: space, dotWidth: width("·"), maxWidth: w,
                                           avoidOrphan: false, measuredLines: measuredLines, measuredWidth: measuredWidth,
                                           strictWidth: strict, keepWhenUnsure: unsure)
        }
        let t = "aaaa bbbb cccc dddd"
        // ① 行数对不上：系统实际比模拟多一行（模拟的断点不可信）
        #expect(!keeps(t, in: 100, measuredLines: 3, unsure: false))
        #expect(keeps(t, in: 100, measuredLines: 3, unsure: true))
        // ② strictWidth 解释不了：系统量出来的最宽一行哪个宽都对不上
        #expect(!keeps(t, in: 100, measuredWidth: 5, strict: true, unsure: false))
        #expect(keeps(t, in: 100, measuredWidth: 5, strict: true, unsure: true))
        // ③ 断点在 judgeSlack 里翻：「aaaa · bbbb cccc dddd」在 105.9 宽里系统是「aaaa · bbbb cccc」/「dddd」（[0, 4]），-0.75 宽里是「aaaa · bbbb」/「cccc dddd」（[0, 3]），
        //    都是两行，都和按规矩排（「aaaa ·」自己一行，[0, 2]）对不上
        #expect(!keeps("aaaa · bbbb cccc dddd", in: 105.9, measuredLines: 2, unsure: false))
        #expect(keeps("aaaa · bbbb cccc dddd", in: 105.9, measuredLines: 2, unsure: true))
        // 一块自己比一行宽（系统一个字一个字地断）不算判不准：两种都接管
        #expect(!keeps("aaaa bbbbbbbbbbbbbbbbbbbb cccc", in: 60, unsure: false))
        #expect(!keeps("aaaa bbbbbbbbbbbbbbbbbbbb cccc", in: 60, unsure: true))
    }

    // MARK: 0b：末行只剩一句整话不算孤字（402 及更宽的判法，82 英）

    private static let power82 = "Power has £318 left, 6 days to go, £53 a day. Steady."

    private func rowsEnd(_ text: String, in maxWidth: CGFloat, sentenceEndOK: Bool) -> [String] {
        let atoms = STFold.atoms(text)
        let f = STFold.flow(atoms: atoms, widths: widths(atoms), space: space, maxWidth: maxWidth, avoidOrphan: true, sentenceEndOK: sentenceEndOK)
        return f.ranges.map { r in
            r.map { i in atoms[i].text + (i < r.upperBound - 1 && atoms[i].gapAfter ? " " : "") }.joined()
        }
    }

    /// 82 英：「Steady.」自己是一句整话，宽屏判法留系统原样（「…£53 a day.」/「Steady.」）；窄屏照旧把「day.」带下去；
    /// 宽屏判法下系统折成这样 = 合规，留原视图（`keepsNaturalWrap` 为 true），窄屏判法 = 违规接管。
    @Test func lastLineThatIsAWholeSentenceIsNotAnOrphanOnWideScreens() {
        #expect(rowsEnd(Self.power82, in: 310, sentenceEndOK: true) == ["Power has £318 left, 6 days to go, £53 a day.", "Steady."])
        #expect(rowsEnd(Self.power82, in: 310, sentenceEndOK: false) == ["Power has £318 left, 6 days to go, £53 a", "day. Steady."])
        let atoms = STFold.atoms(Self.power82)
        func keeps(_ unsure: Bool) -> Bool {
            STFold.keepsNaturalWrap(atoms: atoms, widths: widths(atoms), space: space, dotWidth: width("·"), maxWidth: 310,
                                    avoidOrphan: true, measuredLines: 2, keepWhenUnsure: unsure)
        }
        #expect(keeps(true))
        #expect(!keeps(false))
        // 句末标点的判法：「词或数字 + 标点」、后面可跟引号 / 右括号；「No.」「11.30」这种带点的不算
        #expect(STFold.endsSentence("day.") && STFold.endsSentence("£53.") && STFold.endsSentence("done!\"") && STFold.endsSentence("好了。"))
        #expect(!STFold.endsSentence("No.") && !STFold.endsSentence("11.30") && !STFold.endsSentence("as") && !STFold.endsSentence("."))
        #expect(STFold.startsSentence("Steady.") && STFold.startsSentence("稳。") && STFold.startsSentence("\"Steady"))
        #expect(!STFold.startsSentence("usual.") && !STFold.startsSentence("12.01"))
    }

    /// 「… work as / usual.」前一块不是句末：照旧把「as」带下去，宽屏判法也一样。
    @Test func lastLineAfterNoSentenceEndStillPullsTheWordDown() {
        let t = "xxxxxxxxxx yyyyyyyyyy zzzzzzzzzz as usual."
        #expect(rowsEnd(t, in: 240, sentenceEndOK: true) == ["xxxxxxxxxx yyyyyyyyyy zzzzzzzzzz", "as usual."])
        #expect(rowsEnd(t, in: 240, sentenceEndOK: false) == ["xxxxxxxxxx yyyyyyyyyy zzzzzzzzzz", "as usual."])
        // 前一块是「No.」这种缩写：不当句末，孤字照旧带
        let t2 = "xxxxxxxxxx yyyyyyyyyy zzzzzzzzzz No. Steady."
        #expect(rowsEnd(t2, in: 240, sentenceEndOK: true).last == "No. Steady.")
    }

    /// 窄屏那一支（默认 `sentenceEndOK` / `keepWhenUnsure` 都是 false）结果不变：同一句在窄屏宽里照样把前面那个词带下去。
    @Test func narrowPathIsUnchangedByTheSentenceEndRule() {
        let atoms = STFold.atoms(Self.power82)
        let a = STFold.flow(atoms: atoms, widths: widths(atoms), space: space, maxWidth: 310, avoidOrphan: true)
        let b = STFold.flow(atoms: atoms, widths: widths(atoms), space: space, maxWidth: 310, avoidOrphan: true, sentenceEndOK: false)
        #expect(a == b)
        #expect(a.ranges.count == 2 && a.ranges.last?.count == 2)
    }

    // MARK: 宽屏判法补上系统折行的两个习惯（小屏第 9 轮「午」：42 中「…电力建议」、76 英「power +£4.60」）

    /// 假的「系统」折行：按切点（可带正负号 + 货币符号那一种）贪心折；`pushOut` 时末行只剩一个汉字就把前一个汉字也挪下来。返回（行首块号、最宽一行）。
    private func fakeSystem(_ text: String, in w: CGFloat, signCuts: Bool, pushOut: Bool) -> (starts: [Int], widest: CGFloat) {
        let atoms = STFold.atoms(text)
        let cuts = STFold.hyphenCuts(atoms: atoms, signBeforeCurrency: signCuts) { width($0) }
        let (ps, first) = STFold.pieces(atoms: atoms, widths: widths(atoms), space: space, dotWidth: width("·"), hyphenCuts: cuts)
        var starts = STFold.naturalStarts(ps, space: space, maxWidth: w).starts
        if pushOut, let moved = STFold.pushedOut(starts, atoms: atoms, first: first) { starts = moved }
        return (starts, STFold.widestLine(starts, ps, space: space))
    }

    private func wideKeeps(_ text: String, in w: CGFloat, signCuts: Bool, system: (starts: [Int], widest: CGFloat)) -> Bool {
        let atoms = STFold.atoms(text)
        let cuts = STFold.hyphenCuts(atoms: atoms, signBeforeCurrency: signCuts) { width($0) }
        return STFold.keepsNaturalWrap(atoms: atoms, widths: widths(atoms), space: space, dotWidth: width("·"), maxWidth: w, avoidOrphan: true,
                                       measuredLines: system.starts.count, measuredWidth: system.widest, hyphenCuts: cuts,
                                       strictWidth: true, keepWhenUnsure: true)
    }

    private static let income42 = "公司 · 每月 20 号 · 到了掌柜提了句电力建议"
    private static let receipt76 = "14:06 · 1 stamps back · power +£4.60"

    /// 找一个宽：折成两行、末行只剩最后一个汉字（系统会再挪一个字下来）。
    private func widthWithLoneLastHanzi() -> CGFloat? {
        let atoms = STFold.atoms(Self.income42)
        let (ps, first) = STFold.pieces(atoms: atoms, widths: widths(atoms), space: space, dotWidth: width("·"))
        return stride(from: CGFloat(100), through: 400, by: 0.4).first { w in
            let st = STFold.naturalStarts(ps, space: space, maxWidth: w).starts
            return st.count == 2 && STFold.pushedOut(st, atoms: atoms, first: first) != nil
        }
    }

    @Test func lastLineWithOneHanziIsPushedOutByTheSystemAndJudgedThatWay() throws {
        let w = try #require(widthWithLoneLastHanzi())
        let atoms = STFold.atoms(Self.income42)
        let nat = fakeSystem(Self.income42, in: w, signCuts: false, pushOut: false)
        let sys = fakeSystem(Self.income42, in: w, signCuts: false, pushOut: true)
        // 系统挪过：最宽一行比没挪的短一个汉字宽；挪完仍是两行
        #expect(sys.starts.count == 2 && sys.starts[1] == nat.starts[1] - 1)
        #expect(sys.widest < nat.widest + 0.01)
        // 按规矩排（末行不留孤字）是另一种折法（把「建议」两个字带下去，且「 · 」后断）：和系统挪过的样子不一样 ⇒ 接管（改前：量宽对不上，判不准留原视图）
        let rule = STFold.flow(atoms: atoms, widths: widths(atoms), space: space, maxWidth: w, avoidOrphan: true, sentenceEndOK: true)
        #expect(rule.ranges.count == 2)
        #expect(!wideKeeps(Self.income42, in: w, signCuts: false, system: sys))
    }

    /// 反例一：末行本来就不是单个汉字（不用挪）、折得合规 ⇒ 留原视图。
    @Test func aLastLineThatIsAlreadyFineStaysTheOriginal() throws {
        let atoms = STFold.atoms(Self.income42)
        let (ps, first) = STFold.pieces(atoms: atoms, widths: widths(atoms), space: space, dotWidth: width("·"))
        let w = try #require(stride(from: CGFloat(100), through: 400, by: 0.4).first { w in
            let st = STFold.naturalStarts(ps, space: space, maxWidth: w).starts
            let f = STFold.flow(atoms: atoms, widths: widths(atoms), space: space, maxWidth: w, avoidOrphan: true, sentenceEndOK: true)
            return st.count == 2 && STFold.pushedOut(st, atoms: atoms, first: first) == nil && st == f.ranges.map { first[$0.lowerBound] }
        })
        let sys = fakeSystem(Self.income42, in: w, signCuts: false, pushOut: true)
        #expect(wideKeeps(Self.income42, in: w, signCuts: false, system: sys))
    }

    /// 反例二：按规矩排要多占一行（括号一组放得下一行，整块挪下去）⇒ 宽屏判法不许接管（`rulesNeedMoreRows`）。
    @Test func rulesThatNeedAnExtraRowAreNotTaken() {
        let t = "aaaa (bbbb cccc dddd eeee) · ffff"
        let atoms = STFold.atoms(t)
        #expect(STFold.rulesNeedMoreRows(atoms: atoms, widths: widths(atoms), space: space, maxWidth: 160, avoidOrphan: true, measuredLines: 2))
        #expect(!STFold.rulesNeedMoreRows(atoms: atoms, widths: widths(atoms), space: space, maxWidth: 160, avoidOrphan: true, measuredLines: 3))
    }

    @Test func signBeforeCurrencyIsACutOnlyWhenAsked() {
        let atoms = STFold.atoms("+£4.60")
        #expect(STFold.hyphenCuts(atoms: atoms) { width($0) } == [[]])
        #expect(STFold.hyphenCuts(atoms: atoms, signBeforeCurrency: true) { width($0) } == [[width("+")]])
        // 正负号后面是数字、货币符号前面不是正负号的，不切
        #expect(STFold.hyphenCuts(atoms: STFold.atoms("+4.60 £4.60 -£4.60 \u{2212}£1"), signBeforeCurrency: true) { width($0) }
                == [[], [], [width("-")], [width("\u{2212}")]])
        // 切点放进模拟：「power」「+」「£4.60」三块，「+」后面能断
        let a = STFold.atoms("power +£4.60")
        let cuts = STFold.hyphenCuts(atoms: a, signBeforeCurrency: true) { width($0) }
        let (ps, _) = STFold.pieces(atoms: a, widths: widths(a), space: space, dotWidth: width("·"), hyphenCuts: cuts)
        #expect(ps.count == 3 && ps[1].breakAfter && !ps[1].gapAfter)
    }

    @Test func aSystemBreakBetweenSignAndCurrencyIsJudgedAsRuleBreaking() throws {
        // 找一个宽：系统在「+」和「£」之间断（第二行是「£4.60」）
        let atoms = STFold.atoms(Self.receipt76)
        let w = try #require(stride(from: CGFloat(100), through: 400, by: 0.4).first { w in
            let sys = fakeSystem(Self.receipt76, in: w, signCuts: true, pushOut: false)
            let (_, first) = STFold.pieces(atoms: atoms, widths: widths(atoms), space: space, dotWidth: width("·"),
                                           hyphenCuts: STFold.hyphenCuts(atoms: atoms, signBeforeCurrency: true) { width($0) })
            return sys.starts.count == 2 && sys.starts[1] == first[atoms.count - 1] + 1
        })
        let sys = fakeSystem(Self.receipt76, in: w, signCuts: true, pushOut: false)
        let rule = STFold.flow(atoms: atoms, widths: widths(atoms), space: space, maxWidth: w, avoidOrphan: true, sentenceEndOK: true)
        #expect(rule.ranges.count == 2)
        // 新：模拟得出系统的断法，和按规矩排（「+£4.60」整块）不一样 ⇒ 接管；改前（不认这个切点）：对不上量出来的宽，判不准，留原视图
        #expect(!wideKeeps(Self.receipt76, in: w, signCuts: true, system: sys))
        #expect(wideKeeps(Self.receipt76, in: w, signCuts: false, system: sys))
    }
}
