//
//  STFold.swift —— 窄屏共用折行件（下一版 · 小屏这一批的地基；设计 DA §3 第一类 W1 / W2 / W3，D1 Q10 / Q12 / Q13）
//
//  规矩（只管「怎么断行」，不改一个字、不改读屏标签、不往显示串里塞任何不换行字符）：
//   · W1  用「 · 」连起来的串只在「 · 」处断，「·」留在上一行行尾；一段之内不断（数字 + 单位、「£318 / 1,200」、「31 / 31」、
//         「保到 2027.01.14」、「首月免费」都是一段）。
//   · W3  一整块的东西不拆：名字（店名 / 目标名 / 人名 / 账户名）、「→ 名字」「→ 金额」（箭头跟着后面那一块走）、金额、日期、带连字符的词
//         （D1 Q13：连字符不算断点）。哪些是一整块由调用方用 `blocks:` 告诉它（原句里的子串），不靠猜。
//   · W2  整句的话（D1 Q10：标题、小条、回执标题、用户自己那句都算）照常折，但最后一行不许只剩一个汉字（带不带标点都算）/ 一个 ≤ 6 个字母的英文词 /
//         一个金额（数字）—— 把前面那个词（中文：前面两个字）一起带到下一行（`avoidOrphan: true`）。
//         一段在段里折过（D1 Q12）、它自己落在下一行行首的那一截只剩一个孤字、那一行后面还接着别的段（段尾孤字）也一样，不看 `avoidOrphan`（见 `pullOrphans` ②）。
//         「一个金额」读作一个数：金额、日期（12.01）、时刻（10:24）都算。
//         中文的「前面两个字」只数紧挨着的汉字（碰到空格或字母就停）：「…给掌柜 AI 定店」只带「定」一个字下去，排成「…给掌柜 AI」/「定店」，不拆「掌柜 AI」这个名字。
//   · D1 Q12  一段自己比一行还宽：那一段里照常折（先在空格处，再按字，网址只在「/」后、其次「.」后），仍守 W2 / W3；**绝不截、不加省略号、不缩字**。
//
//  怎么用（后面的写手照这个来）：
//   1. 折行点不再判 `narrow`（505）：一律 `STFoldText(…)`，一行放得下 / 系统折得合规就是原视图，所以宽屏上本来排得好的不会动；
//      `\.stNarrow`（见 `STNarrow.swift`）只决定两件事：窄屏才有的版式（页头挪标题、店面收窄、按钮行换排法……调用方自己 `if narrow`），和 `STFoldText` 里判得严不严
//      （窄屏判法照调用方传的参数；宽屏判法见 `STFoldText` 的说明：先判系统折得合不合规、判不准留原视图）。505 之前宽屏上是裸 `Text` 的折行点传 `wideJudged: true`（宽屏判法）；没传的在宽屏上和以前完全一样（照调用方的参数），原视图带 `.lineLimit(1)` 的页头小字就是这种。
//   2. `STFoldText("原句", style: 字样, blocks: ["→ Japan flights"], avoidOrphan: true, original: 原来的视图)`：原句 + 字样；原句里有「 · 」就按 W1，没有就是整句（W2 / W3）。
//      `original:` 是原来的那个视图（例：`STRich.plain(原句).stType(字样)`，或带 `.lineLimit(1)` 的页头小字），一个字不改地交给它。
//      颜色、`.foregroundStyle` 照常套在外面，里面每一段继承。
//      `slack:`（默认 0）：一行放得下的判据留的余量，理想宽超出可用宽不到这么多也当放得下（字段行用，见 `STFieldFold.hairline`）；
//      `STIdealWidthShell` 是「只改 ViewThatFits 量的理想宽、真排版原样透传」的壳，分区标题（S1）的几档也用它。
//   3. 一行放得下 ⇒ 就是原来那一个视图（`ViewThatFits` 的第一支：原视图按理想宽、一个像素不变，402 上更是只走这一支）；
//      一行放不下 ⇒ 先看原视图**自己折出来的样子**合不合规矩（`STFoldChoice`）：合规（没在「 · 」以外断、没拆整块、没留孤字）就还是原视图，
//      系统排的、一个字不动（多行也保留）；违规才换成一段一段摆（`STFoldLayout`）：按 SwiftUI 实际量出来的每一段的宽（不写死宽度）排成一行一行。
//      判法见 `STFold.keepsNaturalWrap`：按量出来的宽模拟一遍系统的贪心折行，和「按规矩排」的结果比断点；量出来的行数和系统实际的行数对不上、
//      或者断点在误差（`judgeSlack`）内翻来翻去 = 判不准，宁可保留原视图。
//      模拟用的宽是按字样量的（`STMeasure`，没取整；子视图 `Text` 报的宽每块向上取整到像素、十几块加起来比系统真排的宽出近 3 点，模拟的断点会早一块）；
//      在误差里翻来翻去时拿系统实际排出来的最宽一行（原视图在这个宽里量的宽）当裁判，对不上的那个宽不作数（小屏第二轮收口 W9：207 中文第 5 步警告）。
//      接管之后（一段一段摆）仍按子视图量的宽，那是实际画出来的框；整段的高 = 总行数 × 行盒高、向上取整一次，和系统自己排的 `Text` 一样（不是单行高 × 行数）。
//      两种样子外面都合成一个读屏元素，`accessibilityLabel` = 原句一字不差，带静态文字的特征。
//      `naturalWrap: false`：原视图自己不会折行（带 `.lineLimit(1)` 的页头小字），一行放不下就一定接管。
//      带「 · 」的串（W1）一律当 `naturalWrap: false`（`init` 里 `naturalWrap && !text.contains(" · ")`，小屏第二轮 W8 件 5；`splitOnDots: false` 的整句不算，见 `STFold.atoms`）：窄屏上一行放不下就按规矩排，不再先看原视图自己折出来的样子 ——
//      「判系统折得合不合规」在两处判不准：① 恰好排满一行的临界处（W6：「…£449 · 保」排满一行时留了系统折法，「保」「到」拆开）；
//      ② 原视图是裸 `Text(verbatim:)` 时系统的 pushOut 会在末行只剩一个词时把上一行的「·」挤下来（W6 / W7，模拟判不出来）。
//      整句（W2 / W3，没有「 · 」）照旧「违规才接管」。调用方原来为绕这两处传的 `naturalWrap: false` / `!text.contains(" · ")` 留着不碍事（和这里同一个意思）。
//      `judgeDots: true`（小屏兼容档 件 8：弹层副标题、引导步骤小字；已有调用方不传）：带「 · 」的串也先判系统折得合不合规，合规（只在「 · 」后断、没拆整块）就留原视图，一个像素不挪；
//      为避开上面两处判不准：判时用 `strictWidth`（系统量出来的最宽一行 —— 带行尾那个空格 —— 必须能被某个宽上模拟出来的折法解释，解释不了就接管，pushOut 把「·」挤下来就是这样被拦住的）。
//      `glueArrows: true`（compact-switch X6，设计答复 D/answers.md 2.5：路径「设置 › Apple 账户 › 订阅」）：句子里单独成一块的「›」不出现在行首，像「 · 」一样留在上一行行尾
//      （「›」前面那个断点降成最后一级退路，只在这一行实在没有别的断点时才用）；界面上的名字（钮名 / 页名 / App 名 / 产品名）由调用方用 `blocks:` 告诉它、一整块不拆。默认 false（已有调用方一个都没传）。
//      `hug: true`（只配 `naturalWrap: false`）：折成多行时报「最宽那一行的宽」，不报提议宽 —— 放在 HStack 里和别的东西并排、整行要居中的小字用（53 价钱行，小屏第二轮 W8 件 2）；
//      默认 false = 折成多行报提议宽（再排一遍还是同样的行）。
//      系统会在连字符后面断（「late-」/「night」），默认（`hyphen: .always`）模拟不出来：一块里带连字符（`STFold.hasInnerHyphen`）、又放不下一行的，一律按违规接管（D1 Q13：连字符不算断点）。
//      `hyphen: .whenSplit`（小屏兼容档那一轮新接的部件用，已有调用方不传）：给每块带连字符的词量出「到连字符为止」的前缀宽（`STFold.hyphenCuts`），模拟系统在连字符后面断；
//      系统真在连字符处断了才接管（`flow` 永远不在块里断，两边的断点对不上），没断、折得合规就留原视图。
//   4. 纯函数在 `STFold`（原子 `atoms(_:blocks:)`、排行 `lines(…)`、`narrowest(…)`）：喂一串宽 + 可用宽，单测不用模拟器就能钉
//      （只在 393 上出的毛病按 393 的可用宽喂数断言）。
//

import SwiftUI

// MARK: - 纯函数

enum STFold {

    /// 一块的种类（只给 W2 判「孤字」用）。
    enum Kind: Equatable, Sendable {
        case cjk                    // 一个汉字 / 全角字（带着后面的收尾标点）
        case word(letters: Int)     // 英文词（letters = 字母数，不含标点 / 数字外的符号）
        case amount                 // 金额 / 数字（时刻、日期也算一个数）：£32.00、1,200、24、12.01、10:24
        case other                  // 符号（→ ·）、网址碎片等：不算孤字
    }

    /// 一个不再拆的块（= 一个 `Text`）。
    struct Atom: Equatable, Sendable {
        /// 画出来的字；留在行尾的「·」已经带在上一块末尾（「11.24 TUE ·」），块与块之间的那个空格不在里面。
        var text: String
        /// 原来和下一块之间有一个空格（同一行里要留一个空格宽）；中文相邻、同一个词里切开的 = false。
        var gapAfter: Bool
        /// 这一块后面能不能断：nil = 不许（最后一块）；0 = 正常的断点（「 · 」处、整块与整块之间、整句里词与词之间）；
        /// 1 / 2 / 3 = 一段自己比一行还宽时才许的退路（段内空格 / 段内按字、「/」后 / 「.」后）。
        var breakAfter: Int?
        var kind: Kind
        /// 这一块在原句里的字符范围（按 `Character` 数，不含留在行尾的「 ·」）；带亮段的整句（`STFoldRich`）按它切。
        var lo: Int = 0
        var hi: Int = 0
        /// 带着行尾的「 ·」（`text` 末尾那两个字符不是原句这一块自己的字）。
        var dotted: Bool = false
        /// 括号里那一组（506 A）：W1 一段里一对半角 `(…)` / 全角 `（…）`（连括号）算一组，同一组的几块 `group` 相同（= 这一组在原句里的起点）；不在组里 = nil。
        /// 这一组自己放得下一行时，组里面的断点不用（`STFold.flow` 里按宽判，`atoms` 不知道宽）；比一行还宽就照旧段内折。
        var group: Int? = nil
        /// 这一块是三字母币种码，后面紧跟着它的数（不许在中间断，宽二）。
        var gluesNumber: Bool = false
    }

    // MARK: 切原子

    /// 原句 → 原子。
    /// - 句子里有「 · 」：按 W1，每一「段」是一整块（段内的退路级别 1 / 2），段尾那个「·」留在上一块；
    /// - 否则按整句：词与词（空格处）、汉字与汉字之间是正常断点；`blocks` 里列的子串（按出现顺序找）是 W3 的整块，块内只留退路。
    /// - splitOnDots：false = 句子里的「 · 」不算 W1 的分段（当成整句里一个普通的符号）；默认 true。给掌柜气泡那种整句的话用（句子中间夹着「 · 」，例：「吃饭铺本月 £388 · 12 次，上次是昨天…」，
    ///   不是一行用「 · 」连起来的小字），只守 W2 / W3，不按 W1 一律接管。
    static func atoms(_ text: String, blocks: [String] = [], splitOnDots: Bool = true, glueArrows: Bool = false) -> [Atom] {
        let sep = " · "
        guard splitOnDots, text.contains(sep) else { return segmentAtoms(text, blocks: blocks, wholeIsBlock: false, offset: 0, glueArrows: glueArrows) }
        let parts = text.components(separatedBy: sep)
        var out: [Atom] = []
        var offset = 0
        for (i, part) in parts.enumerated() {
            var a = segmentAtoms(part, blocks: [], wholeIsBlock: true, offset: offset, glueArrows: glueArrows, autoGroups: true)
            offset += part.count + sep.count
            guard !a.isEmpty else { continue }
            if i < parts.count - 1 {
                a[a.count - 1].text += " ·"
                a[a.count - 1].dotted = true
                a[a.count - 1].gapAfter = true
                a[a.count - 1].breakAfter = 0
            }
            out += a
        }
        if !out.isEmpty { out[out.count - 1].breakAfter = nil; out[out.count - 1].gapAfter = false }
        return out
    }

    private struct Token {
        var text: String
        var kind: Kind
        var spaceBefore: Bool
        var isCJK: Bool
        var start: Int
        var end: Int
    }

    static let closePunct: Set<Character> = ["，", "。", "、", "：", "；", "！", "？", "」", "』", "）", "】", "》", "〉", "〕", "］", "｝"]
    static let openPunct: Set<Character> = ["「", "『", "（", "【", "《", "〈", "〔", "［", "｛"]

    private static func isCJK(_ ch: Character) -> Bool {
        ch.unicodeScalars.contains { STVerticalText.isUpright($0) }
    }

    private static func segmentAtoms(_ s: String, blocks: [String], wholeIsBlock: Bool, offset: Int, glueArrows: Bool = false,
                                     autoGroups: Bool = false) -> [Atom] {
        let chars = Array(s)
        // 块在原句里的字符范围（按出现顺序找）
        var blockRanges: [Range<Int>] = []
        var cursor = s.startIndex
        for b in blocks where !b.isEmpty {
            guard let r = s.range(of: b, range: cursor..<s.endIndex) else { continue }
            let lo = s.distance(from: s.startIndex, to: r.lowerBound), hi = s.distance(from: s.startIndex, to: r.upperBound)
            blockRanges.append(lo..<hi)
            cursor = r.upperBound
        }

        var tokens: [Token] = []
        var cur: Token?
        var pendingSpace = false
        var openBuffer = ""
        var openStart = 0
        func flush() { if let c = cur { tokens.append(c); cur = nil } }
        for (i, ch) in chars.enumerated() {
            if ch.isWhitespace { flush(); pendingSpace = true; continue }
            if isCJK(ch) {
                if closePunct.contains(ch) {                       // 收尾标点粘前一个字（不出现在行首）
                    if cur != nil { cur!.text.append(ch); cur!.end = i + 1 }
                    else if !tokens.isEmpty { tokens[tokens.count - 1].text.append(ch); tokens[tokens.count - 1].end = i + 1 }
                    else { cur = Token(text: String(ch), kind: .cjk, spaceBefore: false, isCJK: true, start: i, end: i + 1) }
                    continue
                }
                if openPunct.contains(ch) {                        // 开头标点粘后一个字（不出现在行尾）
                    flush()
                    if openBuffer.isEmpty { openStart = i }
                    openBuffer.append(ch)
                    continue
                }
                flush()
                let start = openBuffer.isEmpty ? i : openStart
                cur = Token(text: openBuffer + String(ch), kind: .cjk, spaceBefore: pendingSpace, isCJK: true, start: start, end: i + 1)
                openBuffer = ""; pendingSpace = false
            } else {
                if var c = cur, !c.isCJK, !pendingSpace {
                    c.text.append(ch); c.end = i + 1; cur = c
                } else {
                    flush()
                    let start = openBuffer.isEmpty ? i : openStart
                    cur = Token(text: openBuffer + String(ch), kind: .other, spaceBefore: pendingSpace, isCJK: false, start: start, end: i + 1)
                    openBuffer = ""; pendingSpace = false
                }
            }
        }
        flush()

        func blockID(_ t: Token) -> Int? {
            if wholeIsBlock { return 0 }
            return blockRanges.firstIndex { $0.lowerBound <= t.start && t.end <= $0.upperBound }
        }
        // 括号里那一组（506 A）：只在 W1 的一段里认；一对半角 `(…)` / 全角 `（…）`（连括号）；后面 `flow` 按宽判这一组放不放得下一行。
        var groupRanges: [Range<Int>] = []
        if autoGroups {
            var k = 0
            while k < chars.count {
                let close: Character? = chars[k] == "(" ? ")" : (chars[k] == "（" ? "）" : nil)
                if let close, let j = chars[(k + 1)...].firstIndex(of: close) { groupRanges.append(k..<(j + 1)); k = j + 1 } else { k += 1 }
            }
        }
        func groupOf(_ t: Token) -> Int? {
            groupRanges.first { t.start < $0.upperBound && t.end > $0.lowerBound }.map { offset + $0.lowerBound }
        }
        var out: [Atom] = []
        for (i, t) in tokens.enumerated() {
            let kind = t.isCJK ? Kind.cjk : classify(t.text)
            let next = i + 1 < tokens.count ? tokens[i + 1] : nil
            var level: Int?
            var glue = false
            if let next {
                if let a = blockID(t), a == blockID(next) { level = next.spaceBefore ? 1 : 2 } else { level = 0 }
                // 路径里的「›」（W3，compact-switch 设计答复 D/answers.md 2.5）：和「 · 」一样留在上一行行尾、不出现在行首 ——
                // 「›」前面那个断点只在这一行实在没有别的断点时才用（最后一级退路），断点在「›」后面。
                if glueArrows, next.text == "›" { level = 3 }
                // 数 + 量词不拆（4.4 ③，78 中「3 张欠条」）：一个整数（只有数字和千分位逗号，头尾是数字，不带币种符号和小数点）后面跟着汉字，
                // 不管中间有没有空格，这两块之间不许断（「3」不单独留在行尾）。
                if !t.isCJK, next.isCJK, Self.isPlainNumber(t.text) { level = nil }
                // 三字母币种码 + 数字不拆（宽二：「VND / 11,132,000 left」「limit VND / 4,200,000」）：只管显示的折行，`STMoney` 吐出来的字符串不动。
                // 英镑 / 日元那些用符号的没有「码 + 空格 + 数字」，不受影响；只认真币种码（`Locale.commonISOCurrencyCodes`），「IOU 2」「PM 5」这种不算。
                if !t.isCJK, !next.isCJK, next.spaceBefore, Self.isCurrencyCodeThenNumber(t.text, next.text) { level = nil; glue = true }
            }
            let pieces = t.isCJK ? [t.text] : splitLong(t.text)
            var lo = offset + t.start
            for (j, piece) in pieces.enumerated() {
                let isLast = j == pieces.count - 1
                if isLast {
                    out.append(Atom(text: piece, gapAfter: next?.spaceBefore ?? false, breakAfter: level,
                                    kind: pieces.count == 1 ? kind : .other, lo: lo, hi: lo + piece.count, group: groupOf(t), gluesNumber: glue))
                } else {
                    out.append(Atom(text: piece, gapAfter: false, breakAfter: piece.hasSuffix("/") ? 2 : 3, kind: .other,
                                    lo: lo, hi: lo + piece.count, group: groupOf(t)))
                }
                lo += piece.count
            }
        }
        return out
    }

    private static let currencyCodes = Set(Locale.commonISOCurrencyCodes)

    /// 「VND」+「11,132,000」：前一块恰好是一个真币种码（三个大写字母），后一块（去掉头上的正负号 / 括号）以数字开头。
    static func isCurrencyCodeThenNumber(_ code: String, _ next: String) -> Bool {
        guard code.count == 3, currencyCodes.contains(code) else { return false }
        guard let f = next.first(where: { !"−-+(~≈".contains($0) }) else { return false }
        return f.isNumber
    }

    /// 整数：只有数字和千分位逗号，头尾都是数字（「3」「1,315」；「£3」「3.」「11.30」「3.5」「12:30」不算：带小数点的多半是日期）。
    static func isPlainNumber(_ text: String) -> Bool {
        guard let f = text.first, let l = text.last, f.isNumber, l.isNumber else { return false }
        return text.allSatisfy { $0.isNumber || $0 == "," }
    }

    /// 一个没有空格、够长的词（网址 / 编号）里的退路：「/」后、字母「.」字母之后。短词（≤ 9 个字符）不拆。
    private static func splitLong(_ word: String) -> [String] {
        let chars = Array(word)
        guard chars.count >= 10 else { return [word] }
        var out: [String] = []
        var cur = ""
        for (i, ch) in chars.enumerated() {
            cur.append(ch)
            guard i + 1 < chars.count else { continue }
            let slash = ch == "/"
            let dot = ch == "." && i > 0 && chars[i - 1].isLetter && chars[i + 1].isLetter
            if slash || dot { out.append(cur); cur = "" }
        }
        if !cur.isEmpty { out.append(cur) }
        return out
    }

    /// 一个词的种类：数字 / 金额（去掉头尾的符号后只剩数字、逗号、点、冒号）、≤ 6 个字母的短词等。
    /// 时刻（「10:24.」）和日期（「12.01」）也算「一个数」（compact-switch 设计答复 D/answers.md 2.4：W2「末行不许只剩一个金额」的「金额」读作一个数）：
    /// 冒号只许夹在数字中间（头上的冒号不算；尾上的冒号在下面和别的收尾标点一起先去掉）。
    static func classify(_ text: String) -> Kind {
        var core = Substring(text)
        let lead: Set<Character> = ["(", "[", "+", "-", "−", "~", "≈", "£", "$", "€", "¥", "→", "'", "\"", "‘", "“"]
        let trail: Set<Character> = [".", ",", ";", ":", "!", "?", ")", "]", "%", "'", "\"", "’", "”"]
        while let f = core.first, lead.contains(f) { core.removeFirst() }
        while let l = core.last, trail.contains(l) || closePunct.contains(l) { core.removeLast() }   // 句末的全角标点（「一共 £1,671.99。」）也不算金额的一部分
        if !core.isEmpty, core.first != ":", core.contains(where: { $0.isNumber }),
           core.allSatisfy({ $0.isNumber || $0 == "," || $0 == "." || $0 == ":" }) {
            return .amount
        }
        let letters = text.filter { $0.isLetter }.count
        return letters == 0 ? .other : .word(letters: letters)
    }

    /// 这一块以句末标点收尾：词或数字 + `.` `!` `?` `。` `！` `？`，后面可再跟引号 / 右括号。
    /// 带点的缩写（「No.」「Mr.」「St.」）和「11.30」这种点在中间的不算（点前要是字母或数字，且不是缩写表里的词；点在最后才认）。
    static func endsSentence(_ text: String) -> Bool {
        var chars = Array(text)
        let closers: Set<Character> = ["\"", "'", "’", "”", "」", "』", ")", "）", "]", "】", "》"]
        while let l = chars.last, closers.contains(l) { chars.removeLast() }
        guard let end = chars.last else { return false }
        if "。！？".contains(end) { return chars.count >= 2 }
        guard ".!?".contains(end), chars.count >= 2, let before = chars.dropLast().last, before.isLetter || before.isNumber else { return false }
        if end == "." {
            let word = String(chars.dropLast()).lowercased().trimmingCharacters(in: CharacterSet.letters.inverted)
            if abbreviations.contains(word) { return false }
        }
        return true
    }

    private static let abbreviations: Set<String> = ["no", "mr", "mrs", "ms", "dr", "st", "vs", "jr", "sr", "approx", "inc", "ltd", "co", "e.g", "i.e"]

    /// 这一块是新一句的开头：大写字母 / 汉字开头（前面的引号、左括号不算）。
    static func startsSentence(_ text: String) -> Bool {
        let openers: Set<Character> = ["\"", "'", "‘", "“", "「", "『", "(", "（", "[", "【", "《"]
        guard let f = text.first(where: { !openers.contains($0) }) else { return false }
        return f.isUppercase || isCJK(f)
    }

    /// W2 的「孤字」：一个汉字、一个 ≤ 6 个字母的英文词、一个金额。
    static func isOrphan(_ kind: Kind) -> Bool {
        switch kind {
        case .cjk, .amount: return true
        case .word(let n): return n <= 6
        case .other: return false
        }
    }

    // MARK: 排行

    /// 浮点余量：差不到这么多当作放得下（同 `STSheetOverflow.tolerance` 的思路，这里是排字用的，取小一点）。
    static let tolerance: CGFloat = 0.01

    /// 一行 `range` 的宽：每块的宽之和 + 块与块之间的空格（最后一块后面的不算）。
    static func lineWidth(_ range: Range<Int>, atoms: [Atom], widths: [CGFloat], space: CGFloat) -> CGFloat {
        var w: CGFloat = 0
        for i in range {
            w += widths[i]
            if i < range.upperBound - 1, atoms[i].gapAfter { w += space }
        }
        return w
    }

    struct Flow: Equatable {
        /// 每一行占哪几块。
        var ranges: [Range<Int>]
        /// 每一行末尾那个断点的级别（最后一行没有）。
        var levels: [Int]
        /// 有没有哪一行只能硬放（一块自己比行宽还宽、又没有退路）。
        var forced: Bool
    }

    /// 把 atoms 排进宽 maxWidth 的行里（贪心：每行放尽量多）。
    /// 每行先只认级别最低的断点（正常的断点优先，一段自己放不下才降到退路）；一块自己就比一行宽又没有退路时硬放、`forced = true`，**绝不截**。
    /// - maxLevel：最多许到第几级的退路（`narrowest` 只许 0）；
    /// - avoidOrphan：W2，最后一行只剩一个孤字时把前面那个词（中文前面两个字）带下去。
    /// - sentenceEndOK：末行只剩的那一块自己就是一句整话（它前面一块以句末标点收尾、它自己大写字母 / 汉字开头，见 `endsSentence` / `startsSentence`）= 不算孤字，不往下带
    ///   （82 英「…£53 a day. / Steady.」；只有 402 及更宽的判法传 true，窄屏一个字不改）。
    static func flow(atoms: [Atom], widths: [CGFloat], space: CGFloat, maxWidth: CGFloat,
                     maxLevel: Int = 3, avoidOrphan: Bool = false, sentenceEndOK: Bool = false) -> Flow {
        let n = min(atoms.count, widths.count)
        guard n > 0 else { return Flow(ranges: [], levels: [], forced: false) }
        let atoms = keepingGroupsWhole(atoms, widths: widths, space: space, maxWidth: maxWidth)
        var g = greedy(atoms: atoms, widths: widths, space: space, maxWidth: maxWidth, maxLevel: maxLevel, from: 0)
        pullOrphans(&g.ranges, &g.levels, &g.forced, atoms: atoms, widths: widths, space: space, maxWidth: maxWidth,
                    maxLevel: maxLevel, includeLast: avoidOrphan, sentenceEndOK: sentenceEndOK)
        return Flow(ranges: g.ranges, levels: g.levels, forced: g.forced)
    }

    /// 括号里那一组算一整块（506 A）：同一组（`Atom.group` 相同的连续几块）自己放得下一行时，组里面的断点一个都不用（`breakAfter = nil`），
    /// 这一组只能整块挪到下一行；比一行还宽的组（放不下）照旧在组里折。组前后的断点不动。
    static func keepingGroupsWhole(_ atoms: [Atom], widths: [CGFloat], space: CGFloat, maxWidth: CGFloat) -> [Atom] {
        guard atoms.contains(where: { $0.group != nil }) else { return atoms }
        var out = atoms
        let n = min(atoms.count, widths.count)
        var i = 0
        while i < n {
            guard let g = atoms[i].group else { i += 1; continue }
            var j = i
            while j + 1 < n, atoms[j + 1].group == g { j += 1 }
            if j > i, lineWidth(i..<(j + 1), atoms: atoms, widths: widths, space: space) <= maxWidth + tolerance {
                for k in i..<j { out[k].breakAfter = nil }
            }
            i = j + 1
        }
        return out
    }

    /// 贪心排行（不管孤字）：从第 `from` 块起一行一行排到最后一块（`flow` 的第一步；单测拿它当「没带孤字之前」的样子）。
    static func greedy(atoms: [Atom], widths: [CGFloat], space: CGFloat, maxWidth: CGFloat, maxLevel: Int,
                               from: Int) -> (ranges: [Range<Int>], levels: [Int], forced: Bool) {
        let n = min(atoms.count, widths.count)
        var ranges: [Range<Int>] = []
        var levels: [Int] = []
        var forced = false
        var s = from
        while s < n {
            var w: CGFloat = 0
            var lastFit = s - 1
            var e = s
            while e < n {
                w += widths[e] + (e > s && atoms[e - 1].gapAfter ? space : 0)
                if w > maxWidth + tolerance { break }
                lastFit = e
                e += 1
            }
            if lastFit == n - 1 { ranges.append(s..<n); break }
            var bestLevel = Int.max, bestEnd = -1
            if lastFit >= s {
                for k in s...lastFit {
                    guard let lv = atoms[k].breakAfter, lv <= maxLevel else { continue }
                    if lv < bestLevel { bestLevel = lv; bestEnd = k } else if lv == bestLevel { bestEnd = k }
                }
            }
            if bestEnd < 0 {                       // 这一行里没有能断的地方：硬放到下一个能断的地方
                forced = true
                var k = max(s, lastFit + 1)
                while k < n - 1, atoms[k].breakAfter == nil { k += 1 }
                if k >= n - 1 { ranges.append(s..<n); break }
                bestEnd = k; bestLevel = atoms[k].breakAfter ?? 0
            }
            ranges.append(s..<(bestEnd + 1))
            levels.append(bestLevel)
            s = bestEnd + 1
        }
        return (ranges, levels, forced)
    }

    /// W2：一行只剩一个孤字时，把前面那个词（中文：前面两个字）带下去。带下去之后那一行放不下就不动（下面「段尾孤字」那一种除外，见 ②）。
    /// 管哪几行：
    /// ① 整行就剩一个孤字：一段自己比一行宽、在段里面折过（D1 Q12「仍守 W2」）—— 接在退路（段内断点）后面、又是这一段最后一行的、只剩一个孤字的行，`avoidOrphan` 开没开都管；
    ///    整句最后一行（`includeLast`，调用方开了 `avoidOrphan`）也管；
    /// ② 段尾孤字（compact-switch 设计 D1a：「一段在段里折过，它自己落在最后一行的那一截只剩孤字」）：一段在段里折过，这一段自己落在下一行行首的那一截（到这一段的「·」为止）
    ///    只剩一个孤字，**那一行后面还接着别的段**（「day · next 12.24」「next time · edit under …」）—— 一样把前面那个词带下去，放到那一行的行首。`avoidOrphan` 开没开都管（和 ① 的段内折行一个口径）。
    ///    带下去以后那一行放不下了：后面接着的那几段另起一行（在它们前面的「 · 」处断，W1 允许），从那里起接着往下贪心排；
    ///    带下去以后上一行会空掉：不带。
    /// 只在有「 · 」的串（W1）里碰得到 ②（段尾那一块才带着「 ·」）；整句（W2 / W3）没有这一种。
    private static func pullOrphans(_ ranges: inout [Range<Int>], _ levels: inout [Int], _ forced: inout Bool, atoms: [Atom],
                                    widths: [CGFloat], space: CGFloat, maxWidth: CGFloat, maxLevel: Int, includeLast: Bool,
                                    sentenceEndOK: Bool = false) {
        var i = ranges.count - 1
        var restarts = 0
        while i >= 1 {
            defer { i -= 1 }
            let line = ranges[i]
            let b = line.lowerBound
            guard isOrphan(atoms[b].kind) else { continue }
            let allowed = levels[i - 1]
            let alone = line.count == 1
            if alone {
                let isLast = i == ranges.count - 1
                // 末行只剩一句整话（「…£53 a day. / Steady.」）：不是孤字，不带（只有宽屏判法传 `sentenceEndOK`）
                if sentenceEndOK, isLast, b > 0, endsSentence(atoms[b - 1].text), startsSentence(atoms[b].text) { continue }
                guard isLast || levels[i] == 0 else { continue }                 // 段还没折完的中间行不管
                guard allowed >= 1 || (isLast && includeLast) else { continue }
            } else {
                // ②：这一行的第一块是这一段的最后一块（带「 ·」），而且前面那一行是在这一段里面折断的（退路）
                guard atoms[b].dotted, allowed >= 1 else { continue }
            }
            let prev = ranges[i - 1]
            // 中文的「词」按前面两个字算（DA W2「中文：前面两个字」；孤的是汉字、金额、英文词都一样：「…八九了」「还剩 £200」，别只带走一个字把「还剩」拆开），
            // 但**只数紧挨着的汉字**（compact-switch 设计答复 D/answers.md 第 3 节）：前面第二个不是汉字（字母 / 数字，例「掌柜 AI 定店」里的「AI」），
            // 或者它和前一个汉字之间隔着空格，就只带一个 —— 不把「AI」这样的另一个词一起拖下去、拆了「掌柜 AI」这个名字。
            var want = 1
            if b - 2 >= prev.lowerBound, atoms[b - 1].kind == .cjk, atoms[b - 2].kind == .cjk, !atoms[b - 2].gapAfter { want = 2 }
            var p = b - want
            while p > prev.lowerBound, !(atoms[p - 1].breakAfter.map { $0 <= allowed } ?? false) { p -= 1 }
            if p < prev.lowerBound { p = prev.lowerBound }
            guard p < b else { continue }
            let newLine = p..<line.upperBound
            if lineWidth(newLine, atoms: atoms, widths: widths, space: space) <= maxWidth + tolerance {
                if p == prev.lowerBound {
                    ranges[i - 1] = newLine
                    ranges.remove(at: i)
                    levels.remove(at: i - 1)
                } else {
                    ranges[i - 1] = prev.lowerBound..<p
                    ranges[i] = newLine
                    levels[i - 1] = atoms[p - 1].breakAfter ?? 0
                }
                continue
            }
            // ②：带下去的那几块 + 这一段的最后一块自己一行，后面接着的几段另起一行（上一行会空掉的不带）
            guard !alone, p > prev.lowerBound else { continue }
            let carry = p..<(b + 1)
            guard lineWidth(carry, atoms: atoms, widths: widths, space: space) <= maxWidth + tolerance else { continue }
            let rest = greedy(atoms: atoms, widths: widths, space: space, maxWidth: maxWidth, maxLevel: maxLevel, from: b + 1)
            ranges[i - 1] = prev.lowerBound..<p
            levels[i - 1] = atoms[p - 1].breakAfter ?? 0
            ranges.replaceSubrange(i..., with: [carry] + rest.ranges)
            levels.replaceSubrange(i..., with: [atoms[b].breakAfter ?? 0] + rest.levels)
            forced = forced || rest.forced
            // 后面几行是重排出来的：整个再从最后一行往前过一遍（带下去的次数封顶，防万一来回倒腾）
            restarts += 1
            if restarts < 64 { i = ranges.count }
        }
    }

    /// 最少要多宽才能只在正常断点（级别 0）处断、排进 maxLines 行；放不进（有一段自己比这么宽还宽、又只能在退路处断）回 nil。
    /// 页头小字用：「窄屏上放得下」按两行量（D1 Q5）。
    static func narrowest(atoms: [Atom], widths: [CGFloat], space: CGFloat, maxLines: Int) -> CGFloat? {
        let n = min(atoms.count, widths.count)
        guard n > 0 else { return 0 }
        let one = lineWidth(0..<n, atoms: atoms, widths: widths, space: space)
        func ok(_ w: CGFloat) -> Bool {
            let f = flow(atoms: atoms, widths: widths, space: space, maxWidth: w, maxLevel: 0)
            return !f.forced && f.ranges.count <= maxLines
        }
        var lo = widths.prefix(n).max() ?? 0
        var hi = one
        if ok(lo) { return lo }
        guard ok(hi) else { return nil }
        for _ in 0..<40 {
            let mid = (lo + hi) / 2
            if ok(mid) { hi = mid } else { lo = mid }
            if hi - lo < tolerance { break }
        }
        return hi
    }

    // MARK: 原视图自己折出来的样子合不合规矩

    /// 系统自己折行时的最小单位：一个词 / 一个汉字（带着后面的收尾标点）/ 句中的「·」。
    struct Piece: Equatable, Sendable {
        var width: CGFloat
        /// 后面有一个空格（同一行里要留一个空格宽）。
        var gapAfter: Bool
        /// 系统在这一块后面能断（空格处、汉字前后；一个没有空格的长词里面不能）。
        var breakAfter: Bool
    }

    /// 判「系统自己折出来的样子」时允许的误差（点）：每块的宽是各量各的、系统是整行一起排的，两边差几个零点几；
    /// 模拟的结果在 ±这么多的宽里翻来翻去 = 判不准。
    static let judgeSlack: CGFloat = 0.75

    /// atoms + 每块量出来的宽 → 系统折行的碎块。带「 ·」的那一块拆成「词」和「·」两块（系统会在「·」前面断，这正是 W1 要防的）。
    /// - space：量出来的一个词距（两个词并排比各自单排多出来的宽）；dotWidth：「·」自己的宽。
    /// - first：每个 atom 的第一块是第几块（把「按规矩排」的结果换算成同一把尺子）。
    /// - hyphenCuts：每个 atom 里「到第 k 个内部连字符为止（含连字符）」的前缀宽（`STFold.hyphenCuts`；空 = 不模拟连字符，旧判法）。
    ///   带连字符的 atom 拆成几小片，每片后面都能断、不带空格，用来模拟系统在连字符处断；`first` 仍指这个 atom 的第一片，
    ///   `flow` 永远不在 atom 里断，所以系统真在连字符处断了，两边的断点就对不上。
    static func pieces(atoms: [Atom], widths: [CGFloat], space: CGFloat, dotWidth: CGFloat,
                       hyphenCuts: [[CGFloat]] = []) -> (pieces: [Piece], first: [Int]) {
        let n = min(atoms.count, widths.count)
        var out: [Piece] = []
        var first: [Int] = []
        for i in 0..<n {
            first.append(out.count)
            let a = atoms[i]
            let opportunity = i < n - 1 && (a.gapAfter || a.kind == .cjk || atoms[i + 1].kind == .cjk)
            var word = a.dotted ? max(0, widths[i] - space - dotWidth) : widths[i]
            if i < hyphenCuts.count {
                var done: CGFloat = 0
                for cut in hyphenCuts[i] where cut > done && cut < word + done {
                    out.append(Piece(width: cut - done, gapAfter: false, breakAfter: true))
                    word -= cut - done
                    done = cut
                }
            }
            if a.dotted {
                out.append(Piece(width: word, gapAfter: true, breakAfter: true))
                out.append(Piece(width: dotWidth, gapAfter: a.gapAfter, breakAfter: opportunity))
            } else {
                out.append(Piece(width: word, gapAfter: a.gapAfter, breakAfter: opportunity))
            }
        }
        return (out, first)
    }

    /// 系统的贪心折行：每行放尽量多，在最后一个放得下的断点处断；返回每一行的第一块。
    /// 一块（没有断点的一串）自己就比一行宽 ⇒ `forced`：系统会在这一串里面一个字一个字地断，这里只标出来。
    static func naturalStarts(_ pieces: [Piece], space: CGFloat, maxWidth: CGFloat) -> (starts: [Int], forced: Bool) {
        let n = pieces.count
        guard n > 0 else { return ([], false) }
        var starts = [0]
        var forced = false
        var s = 0
        while s < n {
            var w: CGFloat = 0
            var lastFit = s - 1
            var lastBreak = -1
            var e = s
            while e < n {
                w += pieces[e].width + (e > s && pieces[e - 1].gapAfter ? space : 0)
                if w > maxWidth + tolerance { break }
                lastFit = e
                if pieces[e].breakAfter { lastBreak = e }
                e += 1
            }
            if lastFit == n - 1 { break }
            var next: Int
            if lastBreak >= s {
                next = lastBreak + 1
            } else {
                forced = true
                var k = max(s, lastFit + 1)
                while k < n - 1, !pieces[k].breakAfter { k += 1 }
                if k >= n - 1 { break }
                next = k + 1
            }
            starts.append(next)
            s = next
        }
        return (starts, forced)
    }

    /// 一块字里有没有「字母 / 数字 - 字母 / 数字」的连字符（系统在它后面也能断行；前后有空格的「 - 」、行首 / 行尾的不算）。
    static func hasInnerHyphen(_ text: String) -> Bool {
        let chars = Array(text)
        guard chars.count >= 3 else { return false }
        for i in 1..<(chars.count - 1) where chars[i] == "-" {
            let l = chars[i - 1], r = chars[i + 1]
            if (l.isLetter || l.isNumber) && (r.isLetter || r.isNumber) { return true }
        }
        return false
    }

    /// 带连字符的词放不下一行时怎么判（`STFoldText` / `STFoldChoice` 的 `hyphen:`，传到 `keepsNaturalWrap` 的 `hyphenCuts:`）。
    /// - `.always`（默认，旧判法一字不动）：一块里带连字符、又放不下一行的，一律按违规接管（D1 Q13：连字符不算断点）。
    /// - `.whenSplit`：模拟系统在连字符后面断（「late-」/「night」）；系统真在连字符处断了才接管，没断就照常往下比。
    ///   给这一轮新接的部件用（SE 上系统折得合规的句子留原视图，不被带连字符这一条一刀切接管）；已有调用方不改传参。
    enum Hyphen: Equatable, Sendable {
        case always
        case whenSplit
    }

    /// 每一块里「到第 k 个内部连字符为止（含连字符）」的前缀宽（块里没有连字符 = 空数组）：`width` 是量字的闭包（调用方传 `STMeasure.width(_, 字样)`）。
    /// 连字符的判据同 `hasInnerHyphen`；带行尾「 ·」的那一块只看词本身。带亮段的句子也按基础字样量，近似就够了（亮段的字重不同，差的是零点几点）。
    ///
    /// `signBeforeCurrency`（402 及更宽的判法才传 true，窄屏默认 false 一个字不改）：正负号（+ − -）后面紧跟货币符号（£ $ € ¥）的地方系统也能断
    /// （「power +£4.60」系统折成「power +」/「£4.60」，两个符号都是前缀类、中间没有禁断规则；76 英回执），这一处也算一个切点（可以在块的第一个字符后面，「+£4.60」是一块）。
    static func hyphenCuts(atoms: [Atom], signBeforeCurrency: Bool = false, width: (String) -> CGFloat) -> [[CGFloat]] {
        atoms.map { a in
            let chars = Array(a.dotted ? String(a.text.dropLast(2)) : a.text)
            var cuts: [CGFloat] = []
            if chars.count >= 3 {
                for i in 1..<(chars.count - 1) where chars[i] == "-" {
                    let l = chars[i - 1], r = chars[i + 1]
                    guard (l.isLetter || l.isNumber) && (r.isLetter || r.isNumber) else { continue }
                    cuts.append(width(String(chars[0...i])))
                }
            }
            if signBeforeCurrency, chars.count >= 2 {
                for i in 0..<(chars.count - 1) where signs.contains(chars[i]) && currencies.contains(chars[i + 1]) {
                    cuts.append(width(String(chars[0...i])))
                }
                cuts.sort()
            }
            return cuts
        }
    }

    private static let signs: Set<Character> = ["+", "-", "\u{2212}"]
    private static let currencies: Set<Character> = ["£", "$", "€", "¥"]

    /// 原视图一行放不下、自己折行时：它折出来的样子合不合规矩（W1 只在「 · 」后断、W3 整块不拆、W2 末行不留孤字）？
    /// true = 合规，保留原视图（系统排的，多行也保留）；false = 违规（或判不了），接管、一段一段摆。
    /// 判法：按量出来的宽模拟一遍系统的贪心折行，和「按规矩排」（`flow`）的结果比每一行从哪一块开始；两边一样 = 合规。
    /// - 一块自己比一行宽（`forced`）：系统会在里面一个字一个字地断（网址 / 超长的店名），按违规算，接管（D1 Q12 / Q13）。
    /// - measuredLines：系统实际排出来的行数（原视图在这个宽里量的高 ÷ 行高；不知道传 nil）。比模拟多（句尾那个隐形字被挤到自己一行）
    ///   = 模拟的断点不可信，接管；比模拟少（模拟比系统多折了，量出来的宽差了一点）= 判不准，宁可保留原视图。
    ///   知道行数时，maxWidth 和 ±`judgeSlack` 三个宽里模拟出来的行数和它对不上的宽不作数（系统不可能是按那个宽折的）。
    /// - 在 maxWidth 和 ±`judgeSlack` 三个宽里只要有一个宽里合规 = 判不准或没违规，保留原视图（三个宽都违规才接管）。
    /// - measuredWidth：系统实际排出来的「最宽那一行」的宽（原视图在这个宽里量的宽；`Text` 折成多行时报的是最宽那一行，向上取整到像素；不知道传 nil）。
    ///   三个宽里模拟出来的最宽一行和它差得远的，说明系统其实没按那个宽折（小屏第二轮收口 W9：207 中文第 5 步警告，可用宽 285、前 19 块恰好 284.84，
    ///   模拟在 284.25 处翻到「错」放不下、成了「合规」，系统实际把「错」放在第一行、「的。」落到末行）：这样的宽不作数；三个宽都对不上就照旧三个宽都算。
    /// - hyphenCuts：nil = 旧判法（带连字符的词又放不下一行 = 一律接管）；非 nil（`Hyphen.whenSplit`）= 每块「到第 k 个连字符为止」的前缀宽（`STFold.hyphenCuts`），
    ///   模拟系统在连字符后面断，系统真在那里断了才接管（两边的断点对不上），没断就照常往下比。
    /// - strictWidth：false = 旧判法（最宽一行对得上的宽才筛一遍，一个都对不上就三个宽都算）；true（`STFoldText(judgeDots: true)`，带「 · 」的串也判系统折得合不合规时用）=
    ///   系统量出来的最宽一行必须能被某个宽上模拟出来的折法解释，解释不了就当判不准、接管：**系统折成多行时报的宽带着行尾那个空格**（实测：53 英步骤小字 SE 251 宽，
    ///   第一行 195.6 + 一个词距 6.52 = 202.12，系统报 202.33；放不下行尾空格时报提议宽），所以「最宽一行」和「最宽一行 + 一个词距（不超过提议宽）」都算对得上；
    ///   这一道专拦「系统自己多挪了一块」那种模拟判不出来的折法（文件头 W6 / W7 记的 pushOut：把行尾的「·」挤到下一行行首）：挤了以后最宽一行比模拟的短一个「 ·」，两种宽都对不上，就接管。
    /// - keepWhenUnsure：false = 旧判法（判不准的情形有的留、有的接管，窄屏照旧）；true（402 及更宽，`STFoldText` 在宽屏上传）= 凡是判不准的一律返回 true（留原视图，不接管）：
    ///   行数对不上（系统实际比模拟多）、断点在 `judgeSlack` 里翻、`strictWidth` 解释不了（候选被筛光）。一块自己比一行宽（`forced`，系统一个字一个字地断）不算判不准，照旧接管。
    static func keepsNaturalWrap(atoms: [Atom], widths: [CGFloat], space: CGFloat, dotWidth: CGFloat,
                                 maxWidth: CGFloat, avoidOrphan: Bool, measuredLines: Int? = nil,
                                 measuredWidth: CGFloat? = nil, hyphenCuts: [[CGFloat]]? = nil, strictWidth: Bool = false,
                                 keepWhenUnsure: Bool = false) -> Bool {
        let n = min(atoms.count, widths.count)
        guard n > 1 else { return true }
        // 系统会在连字符后面断（89 英「late-」/「night」），这里量不出连字符前半截的宽、模拟不了：带连字符的词又放不下一行 = 按违规接管（D1 Q13）
        // （`hyphenCuts` 给了前缀宽的，改成模拟：见 `Hyphen.whenSplit`）
        if hyphenCuts == nil, atoms.prefix(n).contains(where: { hasInnerHyphen($0.text) }) { return false }
        let (ps, first) = pieces(atoms: atoms, widths: widths, space: space, dotWidth: dotWidth, hyphenCuts: hyphenCuts ?? [])
        let base = naturalStarts(ps, space: space, maxWidth: maxWidth)
        if base.forced { return false }
        // 系统在「·」前面断了、一行以「·」开头（W1 要防的；宽二：402 上「Biggest: Amazon VND 2,065,000」/「· 10.14」）：
        // 在 maxWidth 和 ±`judgeSlack` 三个宽里，模拟出来行数和最宽一行都和系统量出来的对得上的折法，每一个都有一行从「·」起头 = 确定违规，不算判不准。
        if let m = measuredLines, let mw = measuredWidth, m > 1 {
            let dotPieces = Set(atoms.indices.prefix(n).filter { atoms[$0].dotted }.map { (i: Int) -> Int in (i + 1 < n ? first[i + 1] : ps.count) - 1 })
            if !dotPieces.isEmpty {
                var agreeing: [[Int]] = []
                for dw in [0, -judgeSlack, judgeSlack] {
                    let nat = naturalStarts(ps, space: space, maxWidth: maxWidth + dw)
                    if nat.forced || nat.starts.count != m { continue }
                    // 系统折成多行时报的宽带着行尾那个空格（见下面 `strictWidth` 的注释）：「最宽一行」和「最宽一行 + 一个词距（不超过提议宽）」都算对得上
                    let widest = widestLine(nat.starts, ps, space: space)
                    if abs(widest - mw) <= measuredWidthSlack || abs(min(maxWidth + dw, widest + space) - mw) <= measuredWidthSlack { agreeing.append(nat.starts) }
                    // 系统不留「末行只剩一个词」（iOS 27 实测：402 上「Biggest: Amazon VND 2,065,000 ·」/「10.14」，系统把行尾的「·」挪到下一行行首，第一行只剩「…2,065,000」）：
                    // 模拟的贪心折法没有这一步，多放一份「点挪下去」的折法，量出来的最宽一行对得上它才算数
                    if let pv = pushedDot(nat.starts, pieceCount: ps.count, dotPieces: dotPieces) {
                        let pw = widestLine(pv, ps, space: space)
                        if abs(pw - mw) <= measuredWidthSlack || abs(min(maxWidth + dw, pw + space) - mw) <= measuredWidthSlack { agreeing.append(pv) }
                    }
                }
                if !agreeing.isEmpty, agreeing.allSatisfy({ $0.contains(where: { dotPieces.contains($0) }) }) { return false }
                // 量出来的宽对不上（系统报的宽里带的零头不一样）时，只看提议的宽：模拟出的行数和系统实际行数一样、而且有一行从「·」起头，也算
                if base.starts.count == m, base.starts.contains(where: { dotPieces.contains($0) }) { return false }
            }
        }
        if let m = measuredLines {
            if m > base.starts.count { return keepWhenUnsure }
            if m < base.starts.count { return true }
        }
        var candidates: [(width: CGFloat, starts: [Int])] = []
        for dw in [0, -judgeSlack, judgeSlack] {
            let w = maxWidth + dw
            let nat = naturalStarts(ps, space: space, maxWidth: w)
            if nat.forced { continue }
            // 知道系统实际排了几行：这个宽上模拟出来的行数和它对不上，系统不可能是按这个宽折的，不作数
            // （93 / 94 / 189 英：整句只比可用宽多不到 0.75，+0.75 的宽上整句一行放得下，「模拟 = 按规矩排」恒等，把系统实际折成两行、末行孤字的句子判成了合规）。
            // 基准宽那个候选的行数一定等于 measuredLines（不等的话上面已经返回），至少剩它一个。
            if let m = measuredLines, nat.starts.count != m { continue }
            candidates.append((w, nat.starts))
        }
        let simulated = candidates
        if let measuredWidth {
            let agreeing = candidates.filter { c in
                let widest = widestLine(c.starts, ps, space: space)
                if abs(widest - measuredWidth) <= measuredWidthSlack { return true }
                return strictWidth && abs(min(maxWidth, widest + space) - measuredWidth) <= measuredWidthSlack
            }
            if strictWidth || !agreeing.isEmpty { candidates = agreeing }
        }
        // 402 及更宽、`strictWidth`（带「 · 」的串）：系统在末行只剩一个汉字时会自己再挪一个字下来（pushOut，42 中「…电力建」/「议」→「…电力」/「建议」），
        // 模拟的贪心折法没有这一条。多放一份「挪过」的候选，要它的最宽一行也对得上系统量出来的宽才算数（上面 `strictWidth` 已按量出来的宽筛过，这里再筛一遍）。
        if keepWhenUnsure, strictWidth, let measuredWidth {
            let moved: [(width: CGFloat, starts: [Int])] = simulated.compactMap { c in
                guard let v = pushedOut(c.starts, atoms: atoms, first: first) else { return nil }
                let widest = widestLine(v, ps, space: space)
                guard abs(widest - measuredWidth) <= measuredWidthSlack
                        || abs(min(maxWidth, widest + space) - measuredWidth) <= measuredWidthSlack else { return nil }
                return (c.width, v)
            }
            // 没挪的那份要是也对得上（最宽一行不在被挪的那一行上，量宽分不出两种）：两份并存，下面「站得住的折法不止一种」一律留原视图
            candidates += moved
        }
        for c in candidates {
            let f = flow(atoms: atoms, widths: widths, space: space, maxWidth: c.width, avoidOrphan: avoidOrphan, sentenceEndOK: keepWhenUnsure)
            if c.starts == f.ranges.map({ first[$0.lowerBound] }) { return true }
        }
        // 判不准（`keepWhenUnsure`，402 及更宽的屏用）：系统量出来的最宽一行哪个宽都解释不了（`strictWidth` 筛光了），
        // 或者几个站得住的宽里模拟出的断点不一样（在 `judgeSlack` 里翻）—— 宁可留原视图，不接管。
        if keepWhenUnsure, candidates.isEmpty || Set(candidates.map(\.starts)).count > 1 { return true }
        return false
    }

    /// 系统在末行只剩一个词时把上一行行尾的「·」也挪下来：返回挪过之后每一行的第一块；用不上（末行不是单块 / 上一行不是以「·」结尾 / 上一行只剩这一点）回 nil。
    static func pushedDot(_ starts: [Int], pieceCount: Int, dotPieces: Set<Int>) -> [Int]? {
        guard starts.count >= 2, let last = starts.last, pieceCount - last == 1,
              dotPieces.contains(last - 1), last - 1 > starts[starts.count - 2] else { return nil }
        return Array(starts.dropLast()) + [last - 1]
    }

    /// 系统在末行只剩一个汉字（带收尾标点）时把前一个汉字也挪下来：返回挪过之后每一行的第一块；用不上（末行不是单个汉字 / 前一块不是汉字 / 上一行只剩这一块）回 nil。
    static func pushedOut(_ starts: [Int], atoms: [Atom], first: [Int]) -> [Int]? {
        guard starts.count >= 2, let last = starts.last, atoms.count >= 2,
              first.last == last, atoms[atoms.count - 1].kind == .cjk,
              atoms[atoms.count - 2].kind == .cjk, first[atoms.count - 2] == last - 1,
              last - 1 > starts[starts.count - 2] else { return nil }
        return Array(starts.dropLast()) + [last - 1]
    }

    /// 宽屏上「接管之后行数不许比系统自己折的多」（`STFoldChoiceLayout.takesOver`）：按规矩排出来的行数比系统实际的行数多。
    static func rulesNeedMoreRows(atoms: [Atom], widths: [CGFloat], space: CGFloat, maxWidth: CGFloat, avoidOrphan: Bool, measuredLines: Int) -> Bool {
        flow(atoms: atoms, widths: widths, space: space, maxWidth: maxWidth, avoidOrphan: avoidOrphan, sentenceEndOK: true).ranges.count > measuredLines
    }

    /// 量出来的最宽一行（`Text` 折成多行时报的宽，向上取整到像素：@2x 最多多 0.5）和模拟出来的最宽一行差多少以内算对得上（点）。
    static let measuredWidthSlack: CGFloat = 1

    /// 系统折行模拟出来的最宽一行的宽：每一行 = 从这一行第一块到下一行第一块之前，块宽之和 + 块与块之间的空格（行尾的空格不算）。
    static func widestLine(_ starts: [Int], _ pieces: [Piece], space: CGFloat) -> CGFloat {
        var widest: CGFloat = 0
        for (j, s) in starts.enumerated() {
            let e = j + 1 < starts.count ? starts[j + 1] : pieces.count
            guard s < e else { continue }
            var w: CGFloat = 0
            for k in s..<e {
                w += pieces[k].width
                if k < e - 1, pieces[k].gapAfter { w += space }
            }
            widest = max(widest, w)
        }
        return widest
    }
}

// MARK: - 排版：一行一行摆原子

/// 一块一块（每块一个 `Text`）按 `STFold.flow` 排成一行一行：x 按每块自己量出来的宽（SwiftUI 的 `sizeThatFits(.unspecified)`）累加，
/// 同一行里两块之间有空格的留 `space`（一个空格的宽，调用方量）；每行高 = 一块的高（`.stType` 钉死的行高），行与行紧挨着。
/// 不截、不缩：一块自己比行宽就硬放（`flow` 的 `forced`）。提议宽没给 / 无穷 = 一行。
/// 只有一行时报行宽；折成多行时报提议宽（再排一遍还是同样的行）。
struct STFoldLayout: Layout {
    var atoms: [STFold.Atom]
    var space: CGFloat
    var avoidOrphan: Bool = false
    /// 末行只剩一句整话不算孤字（`STFold.flow(sentenceEndOK:)`，402 及更宽的判法传 true；默认 false = 窄屏一个字不改）。
    var sentenceEndOK: Bool = false
    /// 每一行在宽里靠哪边：0 = 靠左、0.5 = 居中、1 = 靠右（跟着外面的 `multilineTextAlignment`，小票里值那一格每行靠右）。
    var align: CGFloat = 0
    /// 折成多行时报最宽那一行的宽（默认 false = 报提议宽）。
    var hug: Bool = false
    /// 字样的行盒高（`STType.lineBox`，没取整）和屏幕的像素密度（`\.displayScale`）；都给了，行距用行盒高、整段的高 = 系统自己排同样行数的 `Text` 报的高
    /// （每行行盒高、整段向上取整到像素）。不给（0）= 行距和高都按一块 `Text` 报的（已取整到像素的）单行高 × 行数。
    /// 小屏第二轮收口 W9：原来按「单行高 × 行数」，行盒高不是整像素时（mono 11 / 1.55 = 17.05 → 单行 17.5）折成几行的块比系统自己折的高 0.5 点 × 行数，
    /// 窄屏上那一块底下的整屏都往下低 1 像素。
    var lineBox: CGFloat = 0
    var scale: CGFloat = 0

    struct Cache {
        var widths: [CGFloat] = []
        var lineHeight: CGFloat = 0
        var firstBaseline: CGFloat = 0
        var lastBaseline: CGFloat = 0
    }

    func makeCache(subviews: Subviews) -> Cache {
        var c = Cache()
        c.widths = subviews.map { $0.sizeThatFits(.unspecified).width }
        if let f = subviews.first {
            let d = f.dimensions(in: .unspecified)
            c.lineHeight = d.height
            c.firstBaseline = d[.firstTextBaseline]
            c.lastBaseline = d[.lastTextBaseline]
        }
        return c
    }

    func ranges(_ width: CGFloat?, _ cache: Cache) -> [Range<Int>] {
        let n = min(atoms.count, cache.widths.count)
        guard n > 0 else { return [] }
        guard let width, width.isFinite else { return [0..<n] }
        return STFold.flow(atoms: atoms, widths: cache.widths, space: space, maxWidth: width, avoidOrphan: avoidOrphan, sentenceEndOK: sentenceEndOK).ranges
    }

    /// 一段一段摆的尺寸：只有一行报行宽；折成多行报提议宽（再排一遍还是同样的行）；`hug` 时折成多行也报最宽那一行的宽（再排一遍仍是同样的行：最宽那行刚好放得下）。
    func foldSize(_ width: CGFloat?, _ cache: Cache) -> CGSize {
        let rs = ranges(width, cache)
        guard !rs.isEmpty else { return .zero }
        let widest = rs.map { STFold.lineWidth($0, atoms: atoms, widths: cache.widths, space: space) }.max() ?? 0
        var w = widest
        if rs.count > 1, !hug, let p = width, p.isFinite { w = max(p, widest) }
        return CGSize(width: w, height: foldHeight(rows: rs.count, cache))
    }

    /// 行距：给了行盒高就用它（和系统排的 `Text` 一样），没给用一块 `Text` 报的单行高。
    func rowPitch(_ cache: Cache) -> CGFloat { lineBox > 0 && scale > 0 ? lineBox : cache.lineHeight }

    /// `rows` 行的整段高：给了行盒高和像素密度 = 每行行盒高、整段向上取整到像素（和系统自己排同样行数的 `Text` 一样）；没给 = 单行高 × 行数。
    func foldHeight(rows: Int, _ cache: Cache) -> CGFloat {
        guard lineBox > 0, scale > 0 else { return CGFloat(rows) * cache.lineHeight }
        return Self.ceilToPixel(CGFloat(rows) * lineBox, scale: scale)
    }

    /// 向上取整到像素（@3x：35.1 → 35.333…）。除不尽的（@3x）：106 / 3 在浮点里是 35.333333333333336（比真值大一点点），系统再把它向上取整到像素
    /// （按 `高 ÷ (1 / 像素密度)` 算）得 106.00000000000001 → 107 个像素，多 1 像素；这时往下挪半个 ULP，得 35.33333333333333，和系统自己排的 `Text` 报的数一样。
    /// 除得尽的（@2x 的半点）原样不动。
    static func ceilToPixel(_ points: CGFloat, scale: CGFloat) -> CGFloat {
        guard scale > 0 else { return points }
        let pixels = (points * scale - 1e-6).rounded(.up)
        let h = pixels / scale
        return h / (1 / scale) > pixels ? h.nextDown : h
    }

    /// 一段一段摆：`blocks[i]` = 第 i 块的子视图，从 `origin` 起一行一行摆。
    func foldPlace(_ blocks: [LayoutSubview], origin: CGPoint, width: CGFloat, _ cache: Cache) {
        for (row, r) in ranges(width, cache).enumerated() {
            var x = origin.x + align * max(0, width - STFold.lineWidth(r, atoms: atoms, widths: cache.widths, space: space))
            let y = origin.y + CGFloat(row) * rowPitch(cache)
            for i in r {
                blocks[i].place(at: CGPoint(x: x, y: y), anchor: .topLeading, proposal: .unspecified)
                x += cache.widths[i] + (atoms[i].gapAfter ? space : 0)
            }
        }
    }

    /// 一段一段摆时的基线（`bounds.minY` 起算）。
    func foldBaseline(_ guide: VerticalAlignment, width: CGFloat, minY: CGFloat, _ cache: Cache) -> CGFloat? {
        if guide == .firstTextBaseline { return minY + cache.firstBaseline }
        if guide == .lastTextBaseline {
            let rows = ranges(width, cache).count
            return minY + CGFloat(max(0, rows - 1)) * rowPitch(cache) + cache.lastBaseline
        }
        return nil
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        foldSize(proposal.width, cache)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        foldPlace(Array(subviews), origin: bounds.origin, width: bounds.width, cache)
    }

    func explicitAlignment(of guide: VerticalAlignment, in bounds: CGRect, proposal: ProposedViewSize,
                           subviews: Subviews, cache: inout Cache) -> CGFloat? {
        foldBaseline(guide, width: bounds.width, minY: bounds.minY, cache)
    }
}

extension TextAlignment {
    /// 一段一段摆时每行靠哪边（0 左 / 0.5 中 / 1 右）。
    var stFoldAlign: CGFloat {
        switch self {
        case .leading: return 0
        case .center: return 0.5
        case .trailing: return 1
        }
    }
}

/// 带亮段的整句（黑块 / 电力条的底行：`STStripPart` 的 `bold` 那几段只换颜色、不换字体；聊天气泡 / 纸条正文 / 回执小字：亮段还换字体或字重）：
/// 一块一块摆时每块带着自己那段的颜色 / 字体。
/// 亮段怎么找同 `STRich.runs`（按顺序在原句里找）；块按 `STFold.Atom.lo / hi`（原句里的字符范围）切。
/// `color` / `font` 为 nil = 亮段不换颜色 / 不换字体（和 `STRich.text(boldFont:boldColor:)` 的 nil 一个意思）。
struct STFoldRich {
    var chars: [Character]
    var bold: [Bool]
    var color: Color?
    var font: Font?
    /// 亮段换成的字样（量宽用：`font` 是 SwiftUI 的 `Font`，量不了；亮段和别的字同字距，只换字体 / 字重）。给了 = 判「系统折得合不合规」时每块的宽能按亮段分段量准（`width(of:base:)`，
    /// `STFoldChoice.judge`），不用子视图量的宽（每块向上取整到像素，十几块加起来出 2、3 点，模拟的断点比系统实际的早一块）；nil = 旧的，量不准，`judge` 不给宽（已有调用方不传）。
    var boldStyle: STType?

    init(_ text: String, bold words: [String], color: Color? = nil, font: Font? = nil, boldStyle: STType? = nil) {
        self.init(runs: STRich.runs(text, bold: words), color: color, font: font, boldStyle: boldStyle)
    }

    /// 已经切好的段（例：一整句小字里按行拆开之后每一行的那几段）。
    init(runs: [STRich.Run], color: Color? = nil, font: Font? = nil, boldStyle: STType? = nil) {
        chars = Array(runs.map(\.text).joined())
        var mask: [Bool] = []
        for r in runs { mask += Array(repeating: r.bold, count: r.text.count) }
        bold = mask
        self.color = color
        self.font = font
        self.boldStyle = boldStyle
    }

    /// 一块的字宽（CoreText 量的、没取整）：亮段按 `boldStyle` 量、别的按 `base` 量，分段相加（块里亮段和普通段交界处的字距调整忽略，差零点几）；带行尾「 ·」的加上「 ·」按 `base` 的宽。
    /// 没给 `boldStyle` 而这一块里有亮段 = 量不准，返回 nil。
    func width(of atom: STFold.Atom, base: STType) -> CGFloat? {
        var total: CGFloat = 0
        var i = max(0, atom.lo)
        let end = min(atom.hi, chars.count, bold.count)
        while i < end {
            var j = i
            while j < end, bold[j] == bold[i] { j += 1 }
            let style: STType
            if bold[i] {
                guard let boldStyle else { return nil }
                style = boldStyle
            } else {
                style = base
            }
            total += STMeasure.width(String(chars[i..<j]), style)
            i = j
        }
        if atom.dotted { total += STMeasure.width(" ·", base) }
        return total
    }

    /// 一块的字（带亮段的颜色 / 字体；行尾的「 ·」不亮）。
    func attributed(_ atom: STFold.Atom) -> AttributedString {
        var out = AttributedString()
        var i = max(0, atom.lo)
        let end = min(atom.hi, chars.count, bold.count)
        while i < end {
            var j = i
            while j < end, bold[j] == bold[i] { j += 1 }
            var piece = AttributedString(String(chars[i..<j]))
            if bold[i] {
                if let color { piece.foregroundColor = color }
                if let font { piece.font = font }
            }
            out += piece
            i = j
        }
        if atom.dotted { out += AttributedString(" ·") }
        return out
    }
}

/// 一块字（一个 `Text`）：普通整句 = `Text(verbatim:)`；带亮段的 = 按 `STFoldRich` 切出自己那段。
struct STFoldAtomText: View {
    var atom: STFold.Atom
    var style: STType
    var rich: STFoldRich?

    var body: some View {
        if let rich {
            Text(rich.attributed(atom)).stType(style).fixedSize()
        } else {
            Text(verbatim: atom.text).stType(style).fixedSize()
        }
    }
}

// MARK: - 折行件的读屏：里面的子树整个去掉、叠层上放一个元素

extension View {
    /// 折行件（里面有没选中的那一支、量宽探针，摆在屏外 5 万点）的读屏：里面的读屏子树整个去掉（`accessibilityRepresentation { EmptyView() }`，界面测试的树里也不留），
    /// 外面叠一层透明的、和真排版一样大的读屏元素，标签 = 原句，带静态文字的特征。
    /// 为什么不用 `.accessibilityElement(children: .ignore)` 直接套在外面：合成出来的元素的框 = 所有子视图框的并集，屏外那几块把它拉成 `{-49970, …, 50286 × 33}`
    /// （VoiceOver 的框从屏外开始、中心点在屏外两万多点，Voice Control / 界面测试点的地方点空），界面测试的树里子视图还在，同一句话数出 2 份。
    /// 也试过：`.accessibilityHidden(true)`（界面测试的树里被藏的子视图照样在）、整块 `accessibilityRepresentation { Text }`（元素的框还是子视图框的并集）。
    /// 叠层 `Color.clear` 的框 = 折行件真占的地方；不参与排版、不挡点按。
    func stOneReadout(_ label: String) -> some View {
        accessibilityRepresentation { EmptyView() }
            .overlay { Color.clear.accessibilityElement(children: .ignore).accessibilityLabel(Text(verbatim: label)).accessibilityAddTraits(.isStaticText) }
    }

    /// 同上，整个是一颗钮（`Button` 会把里面屏外几块的框并进自己的框）：读屏元素带按钮的特征和默认动作 `activate`。
    func stOneReadout(_ label: String, activate: @escaping () -> Void) -> some View {
        accessibilityRepresentation { EmptyView() }
            .overlay {
                Color.clear.accessibilityElement(children: .ignore).accessibilityLabel(Text(verbatim: label))
                    .accessibilityAddTraits(.isButton).accessibilityAction(.default, activate)
            }
    }

    /// 同上，几段各自读（`STWideCapRow` / `STWidePlaqueRow`）：叠层上一个容器、里面每段一个 `Text`；段数和每段的字不变。
    func stSegmentedReadout<Segments: View>(@ViewBuilder _ segments: () -> Segments) -> some View {
        accessibilityRepresentation { EmptyView() }
            .overlay { Color.clear.accessibilityElement(children: .ignore).accessibilityChildren(children: segments) }
    }
}

/// 一段一段摆好的那一支（读屏合成一个元素，标签 = 原句）。
struct STFoldLines: View {
    var atoms: [STFold.Atom]
    var style: STType
    var label: String
    var avoidOrphan: Bool
    var rich: STFoldRich? = nil
    var hug: Bool = false
    /// 自己带读屏元素（默认）；false = 外面已经套了一个（`STFitGate` 的两支都在外面那一个里：嵌两层，里面那层的叠层元素被摆到屏外，外面的框会被拉出去）。
    var readout: Bool = true

    @Environment(\.multilineTextAlignment) private var textAlignment
    @Environment(\.displayScale) private var displayScale

    @ViewBuilder var body: some View {
        let lines = STFoldLayout(atoms: atoms, space: STMeasure.width(" ", style), avoidOrphan: avoidOrphan, align: textAlignment.stFoldAlign, hug: hug,
                                 lineBox: style.lineBox, scale: displayScale) {
            ForEach(atoms.indices, id: \.self) { i in
                STFoldAtomText(atom: atoms[i], style: style, rich: rich)
            }
        }
        if readout { lines.stOneReadout(label) } else { lines }
    }
}

/// 原视图一行放不下时：它自己折出来的样子合规就保留原视图（系统排的），违规才一段一段摆（`STFold.keepsNaturalWrap`）。
/// 子视图（顺序固定）：0 = 原视图（按给它的宽自己折）；1…n = 每块一个 `Text`（一段一段摆用，也拿来量宽）；
/// n+1 / n+2 / n+3 = 「a」「a a」「·」三个只量宽的小探针（量一个词距、一个「·」的宽）。没选中的、探针都摆到屏外（读屏另外合成一个元素，看不到它们）。
/// ⚠️ 原视图必须是**一个**视图（一个 `Text` 套修饰），不能是 `Group` / 一串并排的视图（子视图个数对不上就不判，一律一段一段摆）。
struct STFoldChoiceLayout: Layout {
    var atoms: [STFold.Atom]
    /// 一段一段摆时的空格宽（`STMeasure`）。
    var space: CGFloat
    var avoidOrphan: Bool = false
    /// 靠哪边（同 `STFoldLayout.align`）；原视图自己折出来的那一块也按它摆在宽里。
    var align: CGFloat = 0
    /// 同 `STFoldLayout.lineBox / scale`（一段一段摆那一支的行距和整段的高）。
    var lineBox: CGFloat = 0
    var scale: CGFloat = 0
    /// 判「系统自己折出来的样子合不合规」用的宽（CoreText 量的、没取整的：每块的宽 / 一个词距 / 一个「·」）。空 = 没有，用子视图量的宽。
    /// 子视图（`Text`）报的宽每块都向上取整到像素（@2x：10.4 → 10.5），十几块加起来比系统真排的宽出 2、3 点，模拟的断点就比系统实际的早一块
    /// （小屏第二轮收口 W9：207 中文第 5 步警告，可用宽 285，前 19 块真宽 284.84、取整后 287.5，模拟让「错」留在第二行，判成合规，系统实际把「错」放在第一行、「的。」成孤字）。
    /// 一段一段摆（接管之后）仍按子视图量的宽，那是实际画出来的框。带亮段的（亮段换了字体，整块按基础字体量不准）不给。
    var judgeWidths: [CGFloat] = []
    var judgeGap: CGFloat = 0
    var judgeDot: CGFloat = 0
    /// 每块「到第 k 个连字符为止」的前缀宽（`STFold.hyphenCuts`，`Hyphen.whenSplit` 才给）；nil = 旧判法（带连字符又放不下一行一律接管）。
    var hyphenCuts: [[CGFloat]]? = nil
    /// 系统量出来的最宽一行必须能被模拟解释（`STFold.keepsNaturalWrap(strictWidth:)`，`STFoldText(judgeDots: true)` 才开）。
    var strictWidth: Bool = false
    /// 判不准的一律留原视图（`STFold.keepsNaturalWrap(keepWhenUnsure:)`，`STFoldText` 在 402 及更宽的屏上传 true）。
    var keepWhenUnsure: Bool = false

    struct Cache {
        var fold = STFoldLayout.Cache()
        /// 量出来的一个词距、一个「·」的宽（判系统折行用）。
        var gap: CGFloat = 0
        var dotWidth: CGFloat = 0
    }

    /// 摆到屏外的偏移（没选中的那一支和探针）。
    private static let offscreen: CGFloat = 50_000

    private func shapeOK(_ subviews: Subviews) -> Bool { !atoms.isEmpty && subviews.count == atoms.count + 4 }
    private var fold: STFoldLayout { STFoldLayout(atoms: atoms, space: space, avoidOrphan: avoidOrphan, sentenceEndOK: keepWhenUnsure, align: align, lineBox: lineBox, scale: scale) }

    func makeCache(subviews: Subviews) -> Cache {
        var c = Cache()
        guard shapeOK(subviews) else { return c }
        let n = atoms.count
        c.fold.widths = (1...n).map { subviews[$0].sizeThatFits(.unspecified).width }
        let d = subviews[1].dimensions(in: .unspecified)
        c.fold.lineHeight = d.height
        c.fold.firstBaseline = d[.firstTextBaseline]
        c.fold.lastBaseline = d[.lastTextBaseline]
        let one = subviews[n + 1].sizeThatFits(.unspecified).width
        let two = subviews[n + 2].sizeThatFits(.unspecified).width
        c.gap = two - 2 * one
        c.dotWidth = subviews[n + 3].sizeThatFits(.unspecified).width
        return c
    }

    /// 在宽 `width` 里是不是该一段一段摆（原视图自己折出来的样子违规 / 判不了）。
    private func takesOver(_ width: CGFloat, subviews: Subviews, cache: Cache) -> Bool {
        guard shapeOK(subviews) else { return true }
        guard cache.gap > 0 else { return !keepWhenUnsure }
        var measured: Int?
        let size = subviews[0].sizeThatFits(ProposedViewSize(width: width, height: nil))
        if cache.fold.lineHeight > 0 {
            let q = size.height / cache.fold.lineHeight
            if abs(q - q.rounded()) < 0.05 { measured = max(1, Int(q.rounded())) }
        }
        let exact = judgeWidths.count == atoms.count && judgeGap > 0
        let ws = exact ? judgeWidths : cache.fold.widths
        let sp = exact ? judgeGap : cache.gap
        let takes = !STFold.keepsNaturalWrap(atoms: atoms, widths: ws, space: sp, dotWidth: exact ? judgeDot : cache.dotWidth,
                                             maxWidth: width, avoidOrphan: avoidOrphan, measuredLines: measured,
                                             measuredWidth: size.width, hyphenCuts: hyphenCuts, strictWidth: strictWidth,
                                             keepWhenUnsure: keepWhenUnsure)
        // 宽屏不多占行：按规矩排出来的行数比系统自己折的还多，宁可留原视图（窄屏不看这一条）
        // 币种码和数被系统拆在两行（宽二）是确定违规：这一种允许多占一行（只在位数多、有「三字码 + 数」时才有，英镑 / 日元样子不变）
        if takes, keepWhenUnsure, let m = measured, !atoms.contains(where: \.gluesNumber),
           STFold.rulesNeedMoreRows(atoms: atoms, widths: ws, space: sp, maxWidth: width, avoidOrphan: avoidOrphan, measuredLines: m) { return false }
        return takes
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        guard shapeOK(subviews) else { return subviews.first?.sizeThatFits(proposal) ?? .zero }
        guard let w = proposal.width, w.isFinite else { return subviews[0].sizeThatFits(proposal) }
        if takesOver(w, subviews: subviews, cache: cache) { return fold.foldSize(w, cache.fold) }
        // 原视图自己折行：只给宽、不给高（外面的栈量最小高时给的 0 / 一行高会把它截成「…」；一段一段摆的那一支同样不看高）
        let s = subviews[0].sizeThatFits(ProposedViewSize(width: w, height: nil))
        return CGSize(width: max(w, s.width), height: s.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        guard shapeOK(subviews) else {
            subviews.first?.place(at: bounds.origin, anchor: .topLeading, proposal: proposal)
            return
        }
        let n = atoms.count
        let away = CGPoint(x: bounds.minX - Self.offscreen, y: bounds.minY)
        let blocks = (1...n).map { subviews[$0] }
        if takesOver(bounds.width, subviews: subviews, cache: cache) {
            subviews[0].place(at: away, anchor: .topLeading, proposal: ProposedViewSize(width: bounds.width, height: nil))
            fold.foldPlace(blocks, origin: bounds.origin, width: bounds.width, cache.fold)
        } else {
            let p = ProposedViewSize(width: bounds.width, height: nil)
            let w = subviews[0].sizeThatFits(p).width
            subviews[0].place(at: CGPoint(x: bounds.minX + align * max(0, bounds.width - w), y: bounds.minY), anchor: .topLeading, proposal: p)
            for b in blocks { b.place(at: away, anchor: .topLeading, proposal: .unspecified) }
        }
        for k in (n + 1)...(n + 3) { subviews[k].place(at: away, anchor: .topLeading, proposal: .unspecified) }
    }

    func explicitAlignment(of guide: VerticalAlignment, in bounds: CGRect, proposal: ProposedViewSize,
                           subviews: Subviews, cache: inout Cache) -> CGFloat? {
        guard shapeOK(subviews) else { return nil }
        guard guide == .firstTextBaseline || guide == .lastTextBaseline else { return nil }
        if takesOver(bounds.width, subviews: subviews, cache: cache) {
            return fold.foldBaseline(guide, width: bounds.width, minY: bounds.minY, cache.fold)
        }
        let d = subviews[0].dimensions(in: ProposedViewSize(width: bounds.width, height: nil))
        return bounds.minY + d[guide]
    }
}

/// `STFoldChoiceLayout` 的视图（读屏合成一个元素，标签 = 原句；原视图自己的读屏信息不用，标签一样）。
struct STFoldChoice<Original: View>: View {
    var atoms: [STFold.Atom]
    var style: STType
    var label: String
    var avoidOrphan: Bool
    var rich: STFoldRich? = nil
    /// 带连字符的词放不下一行时怎么判（`STFold.Hyphen`）：默认 `.always` = 旧判法。
    var hyphen: STFold.Hyphen = .always
    /// 带「 · 」的串也判系统折得合不合规时开（`STFoldText(judgeDots:)`）：系统量出来的最宽一行必须能被模拟解释，否则接管。
    var strictWidth: Bool = false
    /// 判不准的一律留原视图（`STFoldText` 在 402 及更宽的屏上传 true）。
    var keepWhenUnsure: Bool = false
    var original: Original

    @Environment(\.multilineTextAlignment) private var textAlignment
    @Environment(\.displayScale) private var displayScale

    /// `.whenSplit` 时每块「到第 k 个连字符为止」的前缀宽（按基础字样量；带亮段的也一样，近似）；`.always` = nil。
    private var hyphenCuts: [[CGFloat]]? {
        hyphen == .whenSplit ? STFold.hyphenCuts(atoms: atoms, signBeforeCurrency: keepWhenUnsure) { STMeasure.width($0, style) } : nil
    }

    /// 判系统折行用的宽（见 `STFoldChoiceLayout.judgeWidths`）：不带亮段的按字样量（`STMeasure`，没取整）；带亮段的按亮段分段量（`STFoldRich.boldStyle` 给了才行），没给就不给（空）。
    private var judge: (widths: [CGFloat], gap: CGFloat, dot: CGFloat) {
        let gap = STMeasure.width("a a", style) - 2 * STMeasure.width("a", style)
        let dot = STMeasure.width("·", style)
        guard let rich else { return (atoms.map { STMeasure.width($0.text, style) }, gap, dot) }
        // 带亮段的：给了亮段的字样（`STFoldRich.boldStyle`）就按亮段分段量；没给的量不准，不给宽（用子视图量的，和以前一样）。
        guard rich.boldStyle != nil else { return ([], 0, 0) }
        let widths = atoms.compactMap { rich.width(of: $0, base: style) }
        return widths.count == atoms.count ? (widths, gap, dot) : ([], 0, 0)
    }

    var body: some View {
        STFoldChoiceLayout(atoms: atoms, space: STMeasure.width(" ", style), avoidOrphan: avoidOrphan, align: textAlignment.stFoldAlign,
                           lineBox: style.lineBox, scale: displayScale,
                           judgeWidths: judge.widths, judgeGap: judge.gap, judgeDot: judge.dot, hyphenCuts: hyphenCuts, strictWidth: strictWidth,
                           keepWhenUnsure: keepWhenUnsure) {
            original
            ForEach(atoms.indices, id: \.self) { i in
                STFoldAtomText(atom: atoms[i], style: style, rich: rich)
            }
            Text(verbatim: "a").stType(style).fixedSize()
            Text(verbatim: "a a").stType(style).fixedSize()
            Text(verbatim: "·").stType(style).fixedSize()
        }
        .stOneReadout(label)
    }
}

/// 原来的视图（一行放得下）或排好的另一支（放不下）。判据只看「原视图按理想宽排一行，放不放得进现在给它的宽」：
/// 放得下 ⇒ 原视图（`ViewThatFits` 的第一支；原视图自己的 `Text` / 修饰不动，按理想宽，所以和原来逐点一样）；
/// 放不下 ⇒ `STFoldChoice`（原视图自己折出来的样子合规就还是原视图，违规才一段一段摆；`naturalWrap == false` 的直接 `STFoldLines`）。
///
/// 折行规矩对所有宽都接（505）：折行点不再判 `narrow`，一律交给这个件。**判法按宽分两种**（`body` 里读 `\.stNarrow`，`init` 只存调用方原样传的值）：
///  · 窄屏（`stNarrow`，窗口宽 < 402，折叠屏上按格宽）：调用方传的参数原样生效（下面各字段的说法）；
///  · 宽屏且调用方传了 `wideJudged: true`（505 才新接到宽屏的折行点）：`judgeDots` 当 true（只给带「 · 」的串，见 `judging`）、`hyphen` 当 `.whenSplit`、`naturalWrap` 当 true（带「 · 」的串也先判系统折得合不合规），
///    且 `keepWhenUnsure`（判不准 = 行数对不上 / 断点在 `judgeSlack` 里翻 / `strictWidth` 解释不了，一律留原视图）：一行放得下、系统折得合规的，一个像素不挪。
///    且接管之后的行数不许比系统自己折的多（`STFoldChoiceLayout.takesOver`：宽屏上不多占行）；
///  · 宽屏上没传 `wideJudged` 的（505 之前宽屏上就一直走折行件的调用方，例：`STField` 的值、页头副标题）：和以前完全一样，照调用方的参数，402 一个像素不变。
struct STFoldText<Original: View>: View {
    var atoms: [STFold.Atom]
    var style: STType
    var label: String
    var avoidOrphan: Bool
    /// 一行放得下的判据留的余量：理想宽超出可用宽不到这么多（不到半个字的字边）也当放得下（默认 0 = 严格；字段行用 `STFieldFold.hairline`，见那里）。
    var slack: CGFloat
    /// 原视图自己放不下一行时会不会自己折行（调用方传的值）。带 `.lineLimit(1)`（放不下就截）的页头小字填 false：放不下一定接管。
    private var callerNaturalWrap: Bool
    /// 带连字符的词放不下一行时怎么判（调用方传的值，窄屏用）：`.always`（默认，旧判法一字不动：带连字符又放不下一行一律接管）；
    /// `.whenSplit`：模拟系统在连字符后面断，系统真在连字符处断了才接管，没断、折得合规就留原视图（只配 `naturalWrap`，带「 · 」的串 / `naturalWrap: false` 不看这一项）。
    var hyphen: STFold.Hyphen
    /// 带亮段的整句（黑块 / 电力条的底行）：一块一块摆时每块带着自己那段的颜色；nil = 没有亮段。
    var rich: STFoldRich?
    /// 折成多行时报最宽那一行的宽（只配 `naturalWrap: false`，见文件头）。
    var hug: Bool
    /// 带「 · 」的串也先判系统折得合不合规（调用方传的值，窄屏用；默认 false = 一律接管，见文件头）；true = 和整句一样「违规才接管」，系统只在「 · 」后断、没拆整块、没留孤字就留原视图，
    /// 判时要求系统量出来的最宽一行能被模拟解释（`STFold.keepsNaturalWrap(strictWidth:)`，拦 pushOut 那种模拟判不出来的折法）。
    /// 弹层副标题（`STBottomSheet.sub`）、引导步骤小字用：SE / 393 上系统本来就折得合规的，一个像素不挪。
    var judgeDots: Bool
    /// 宽屏上按宽屏判法（见上）、一行放得下的那一支不套 `.fixedSize`（原视图按给它的宽排、和没套折行件时逐点一样）。
    /// 505 之前宽屏上是裸 `Text`（`if narrow { STFoldText } else { Text }`）的折行点传 true：402 上放得下的字一个像素不动
    /// （`.fixedSize` 让原视图按理想宽报尺寸，居中的小字，22 英小格「Postbox」，在格子里的位置会差不到 1 个像素）。
    /// 窄屏不看这一项（窄屏上一直是 `.fixedSize`、照调用方的参数）；没传的在宽屏上和以前完全一样。
    var wideJudged: Bool
    /// 句子里有「 · 」分段（窄屏的 `naturalWrap` 要并进去：`splitOnDots && text.contains(" · ")`）。
    private var hasDotSegments: Bool
    var original: Original

    @Environment(\.stNarrow) private var narrow

    init(_ text: String, style: STType, blocks: [String] = [], avoidOrphan: Bool = false, slack: CGFloat = 0,
         naturalWrap: Bool = true, hyphen: STFold.Hyphen = .always, rich: STFoldRich? = nil, hug: Bool = false,
         splitOnDots: Bool = true, judgeDots: Bool = false, glueArrows: Bool = false,
         wideJudged: Bool = false, original: Original) {
        self.atoms = STFold.atoms(text, blocks: blocks, splitOnDots: splitOnDots, glueArrows: glueArrows)
        self.style = style
        self.label = text
        self.avoidOrphan = avoidOrphan
        self.slack = slack
        self.callerNaturalWrap = naturalWrap
        self.hyphen = hyphen
        self.rich = rich
        self.hug = hug
        self.judgeDots = judgeDots
        self.wideJudged = wideJudged
        self.hasDotSegments = splitOnDots && text.contains(" · ")
        self.original = original
    }

    /// 窄屏判法里原视图会不会自己折行：带「 · 」的串一律 false（见文件头），`judgeDots` 开了的除外；调用方传 false 的也是 false。
    var naturalWrap: Bool { callerNaturalWrap && (judgeDots || !hasDotSegments) }

    /// 这一回用哪套判法（窄屏 / 没传 `wideJudged` = 调用方的值；宽屏 + `wideJudged` = 先判系统折得合不合规、判不准留原视图）。
    private var judging: (naturalWrap: Bool, hyphen: STFold.Hyphen, judgeDots: Bool, keepWhenUnsure: Bool) {
        if narrow || !wideJudged {
            return (naturalWrap, hyphen, judgeDots, false)
        }
        // 宽屏：`judgeDots`（= 带「 · 」的串也判、系统量出来的最宽一行必须能被模拟解释）只给带「 · 」的串；不带的不开 `strictWidth`：
        // 22 英小格「Lights 2 / 4」（字宽 48.7、mono 7 + 字距）系统报的最宽一行比 `STMeasure` 量的宽约 2.4，`strictWidth` 解释不了，判成「不准」留了原视图。
        return (true, .whenSplit, judgeDots || hasDotSegments, true)
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            oneLine
            folded
        }
    }

    /// 一行放得下的那一支（原视图按理想宽）；有余量时只让「理想宽」少报 `slack`，真排的时候原样。
    @ViewBuilder private var oneLine: some View {
        if wideJudged, !narrow {
            STIdealWidthShell(extra: -slack) { original }
        } else if slack > 0 {
            STIdealWidthShell(extra: -slack) { original.fixedSize(horizontal: true, vertical: false) }
        } else {
            original.fixedSize(horizontal: true, vertical: false)
        }
    }

    @ViewBuilder private var folded: some View {
        let j = judging
        if j.naturalWrap {
            STFoldChoice(atoms: atoms, style: style, label: label, avoidOrphan: avoidOrphan, rich: rich, hyphen: j.hyphen,
                         strictWidth: j.judgeDots, keepWhenUnsure: j.keepWhenUnsure, original: original)
        } else {
            STFoldLines(atoms: atoms, style: style, label: label, avoidOrphan: avoidOrphan, rich: rich, hug: hug)
        }
    }
}

// MARK: - 宽屏上「几段并排」折坏了没有、要不要换成叠开的样子（辰补）

/// 402 及更宽的屏上，几个地方的字不走 `STFoldText` 的折行点（黑块 / 电力条的底行 `STCapRow`、街口牌子 `STPlaque`、大数右边的小字 `STBlackBlockSide`），
/// 一行放不下时是几段并排各折各的（`STFlexRow`）或一个裸 `Text`；窄屏那一支早就按规矩排了。这一族纯函数回答：这一处 402 上现在的样子要不要换成窄屏那一份。
/// 口径（四条，按顺序判；判不准留原样）：
///  ① 一行放得下 → 原样，一个像素不动；
///  ② 放不下，但现在折得合规矩（`keepsNaturalWrap`：没在「 · 」以外断段、没拆整块、末行没剩孤字；判不准也当合规）→ 原样；
///  ③ 折坏了，而且按规矩排的行数 ≤ 现在的行数 → 换成按规矩排的；
///  ④ 折坏了，但按规矩排要多占一行 → 原样。
extension STFold {

    /// 几段怎么摆：`.flex` = 并排、放不下按 flex-shrink 各自收窄（`STFlexRow`，段间 `gap`）；`.rows` = 每一段（「\n」隔开的一行）各占一行、都给整行宽。
    enum WideArrangement: Equatable, Sendable {
        case flex(gap: CGFloat)
        case rows
        var isFlex: Bool { if case .flex = self { return true } else { return false } }
    }

    /// 一段的数据（调用方量好）。
    struct WideSeg {
        /// 这一段一行的宽（理想宽，`sizeThatFits(.unspecified)`）。
        var base: CGFloat
        /// `.flex` 收窄的下限（`stMinContentWidth`；没有 = 不能收窄）。
        var minContent: CGFloat?
        /// 这一段的原子和每块的宽（`STMeasure`）、词距、「·」的宽、连字符前缀宽（`Hyphen.whenSplit`）。
        var atoms: [Atom]
        var atomWidths: [CGFloat]
        var space: CGFloat
        var dot: CGFloat
        var hyphenCuts: [[CGFloat]]?
        /// 系统把这一段排进宽 `w` 时实际占几行、最宽那一行多宽（量出来的：这一段的原视图在这个宽里的 `sizeThatFits`）。
        var system: (CGFloat) -> (lines: Int, width: CGFloat)
        /// 空段（只有一边有字时另一边是空串）不参与判断。
        var isEmpty: Bool { base <= STMetaRow.emptyWidth }
    }

    enum WideWhy: Equatable, Sendable {
        /// ① 一行放得下。
        case oneLine
        /// ② 现在折得合规矩（判不准也算）。
        case compliant
        /// ④ 折坏了，但按规矩排要多占一行。
        case moreRows
    }

    enum WideChoice: Equatable, Sendable {
        case original(WideWhy)
        /// ③ 换成窄屏那一份。
        case stacked
        var isStacked: Bool { self == .stacked }
    }

    /// `STFlexRow.widths` 的纯函数版（Flexbox §9.7，只有 shrink、只有 min 约束；下限 = min-content + `STFlexRow.minSlack`，不超过 max-content）。
    static func flexWidths(bases: [CGFloat], mins: [CGFloat?], gap: CGFloat, width: CGFloat) -> [CGFloat] {
        guard !bases.isEmpty else { return [] }
        let avail = width - gap * CGFloat(bases.count - 1)
        if bases.reduce(0, +) <= avail { return bases }
        let floors = bases.indices.map { i -> CGFloat in
            guard let m = mins[i] else { return bases[i] }
            return min(m + STFlexRow.minSlack, bases[i])
        }
        var target = bases
        var frozen = Array(repeating: false, count: bases.count)
        for _ in 0..<bases.count + 1 {
            var used: CGFloat = 0, scaled: CGFloat = 0
            for i in bases.indices {
                if frozen[i] { used += target[i] } else { used += bases[i]; scaled += bases[i] }
            }
            guard scaled > 0 else { break }
            let free = avail - used
            var violation: CGFloat = 0
            var clamped = Array(repeating: false, count: bases.count)
            for i in bases.indices where !frozen[i] {
                let t = bases[i] + free * bases[i] / scaled
                if t < floors[i] { target[i] = floors[i]; violation += floors[i] - t; clamped[i] = true } else { target[i] = t }
            }
            if violation > 0 {
                for i in bases.indices where clamped[i] { frozen[i] = true }
            } else {
                break
            }
        }
        return target
    }

    /// 每一段在这一排里实际拿到的宽。
    static func wideWidths(_ segs: [WideSeg], arrangement: WideArrangement, width: CGFloat) -> [CGFloat] {
        switch arrangement {
        case .flex(let gap):
            return flexWidths(bases: segs.map(\.base), mins: segs.map(\.minContent), gap: gap, width: width)
        case .rows:
            return segs.map { _ in width }
        }
    }

    /// ① 一行放得下吗（`.flex`：几段 + 间隔 ≤ 宽；`.rows`：最宽那一行 ≤ 宽）。
    static func wideFitsOneLine(_ segs: [WideSeg], arrangement: WideArrangement, width: CGFloat) -> Bool {
        switch arrangement {
        case .flex(let gap):
            return segs.reduce(0) { $0 + $1.base } + gap * CGFloat(max(0, segs.count - 1)) <= width + tolerance
        case .rows:
            return (segs.map(\.base).max() ?? 0) <= width + tolerance
        }
    }

    /// 现在这一排占几行：`.flex` = 各段里最多的（并排）；`.rows` = 各行相加（叠着）。
    static func wideRowsNow(_ segs: [WideSeg], arrangement: WideArrangement, widths: [CGFloat]) -> Int {
        let lines = zip(segs, widths).map { (s: WideSeg, w: CGFloat) -> Int in s.isEmpty ? 0 : (s.base <= w + tolerance ? 1 : s.system(w).lines) }
        switch arrangement {
        case .flex: return lines.max() ?? 0
        case .rows: return lines.reduce(0, +)
        }
    }

    /// 这一排现在折得合不合规矩（②）：每一段只要自己被折了（占 > 1 行），就按 `keepsNaturalWrap` 判；判不准算合规（`keepWhenUnsure`）。
    static func wideIsCompliant(_ segs: [WideSeg], arrangement: WideArrangement, widths: [CGFloat], avoidOrphan: Bool) -> Bool {
        for (s, w) in zip(segs, widths) where !s.isEmpty && s.base > w + tolerance {
            let sys = s.system(w)
            guard sys.lines > 1 else { continue }
            let dotted = s.atoms.contains { $0.dotted }
            let ok = keepsNaturalWrap(atoms: s.atoms, widths: s.atomWidths, space: s.space, dotWidth: s.dot, maxWidth: w,
                                      avoidOrphan: avoidOrphan, measuredLines: sys.lines, measuredWidth: sys.width,
                                      hyphenCuts: s.hyphenCuts, strictWidth: dotted, keepWhenUnsure: true)
            if !ok { return false }
        }
        return true
    }

    /// 四条口径。`stackedRows` = 换成窄屏那一份之后占几行（惰性：①②用不着就不量）。
    static func wideChoice(_ segs: [WideSeg], arrangement: WideArrangement, width: CGFloat, avoidOrphan: Bool,
                           stackedRows: () -> Int) -> WideChoice {
        guard width > 1, width.isFinite else { return .original(.oneLine) }
        if segs.allSatisfy(\.isEmpty) || wideFitsOneLine(segs, arrangement: arrangement, width: width) { return .original(.oneLine) }
        let widths = wideWidths(segs, arrangement: arrangement, width: width)
        // 位数多（收尾）：句子里有「三字码 + 数」、一行放不下，而换成窄屏那一份（上下叠、都靠左、段里只在「 · 」后折）不比现在多占行 ⇒ 直接换，不等 ② 判：
        // 并排时两段互相挤（402 越南盾 01 英「Closed / 21 / 23 / days」挤成窄窄三行、13 英限额那行折出孤零零的「go」），叠开之后各段都有整行宽，行数一样。
        // 英镑 / 日元 / 韩元没有三字码，进不来，样子不变。
        if arrangement.isFlex, segs.contains(where: { (s: WideSeg) -> Bool in s.atoms.contains(where: \.gluesNumber) }),
           stackedRows() <= wideRowsNow(segs, arrangement: arrangement, widths: widths) { return .stacked }
        if wideIsCompliant(segs, arrangement: arrangement, widths: widths, avoidOrphan: avoidOrphan) { return .original(.compliant) }
        // 句子里有「三字码 + 数」（`gluesNumber`：「Limit VND 4,200,000 · …」，宽三：402 越南盾 13 英），而系统自己折得不合规矩（上面 ② 已判过），
        // 就换成窄屏那一份、允许比系统自己折的多占一行（同 `STFoldChoiceLayout.takesOver` 的那一条；只在位数多、有「三字码 + 数」时才有，英镑 / 日元样子不变）。
        // 判的是「含三字码 + 数、折法不合规」，不是「码和数确实被拆在两行」：窄屏那一份里码和数永远粘在一起，所以拿来换总是对的。
        if segs.contains(where: { (s: WideSeg) -> Bool in s.atoms.contains(where: \.gluesNumber) }) { return .stacked }
        return stackedRows() <= wideRowsNow(segs, arrangement: arrangement, widths: widths) ? .stacked : .original(.moreRows)
    }

    /// 一段字（带或不带「 · 」）按窄屏那份规矩排进宽 `width` 的每一行（单测用；窄屏 `STFoldText` 的纯函数版：有「 · 」只在「 · 」后断；
    /// 没有的整句，一行放得下一行，放不下按词贪心）。`measure` 量一块字的宽。
    static func ruleLines(_ text: String, width: CGFloat, measure: (String) -> CGFloat, avoidOrphan: Bool = false) -> [String] {
        let atoms = atoms(text)
        guard !atoms.isEmpty else { return [] }
        let widths = atoms.map { measure($0.text) }
        let space = measure("a a") - 2 * measure("a")
        let f = flow(atoms: atoms, widths: widths, space: space, maxWidth: width, avoidOrphan: avoidOrphan)
        return f.ranges.map { r in r.map { atoms[$0].text }.enumerated().reduce("") { acc, e in
            let (k, t) = e
            return k == 0 ? t : acc + (atoms[r.lowerBound + k - 1].gapAfter ? " " : "") + t
        } }
    }
}

/// 宽屏上「原样 / 换成窄屏那一份」二选一（判据全在 `STFold.wideChoice`）。子视图 = 原样、窄屏那一份、再每一段一个探针（原样那一段的视图，只用来量，摆到屏外）。
/// 一行放得下（①）、折得合规（②）、折坏了但换了要多占一行（④）都摆原样，位置和尺寸一个像素不变（原样那个视图按调用方给的提议原样量、原样摆）；
/// 只有折坏了而且换了不多占行（③）才摆窄屏那一份。没选中的那一支和探针摆到屏外。
struct STWideFoldChoiceLayout: Layout {
    var arrangement: STFold.WideArrangement
    /// 每一段的原子（和探针一一对应）。
    var atoms: [[STFold.Atom]]
    var style: STType
    var avoidOrphan: Bool = true
    /// 大数右边的小字挂在基线对齐的 `HStack` 里：首 / 末行基线跟着选中的那一支（裸 `Text` 本来就有）；底行和牌子本来没有，不转。
    var forwardsBaseline: Bool = false

    struct Cache {
        var memo: [Int: STFold.WideChoice] = [:]
    }

    private static let offscreen: CGFloat = 50_000

    func makeCache(subviews: Subviews) -> Cache { Cache() }

    private func shapeOK(_ subviews: Subviews) -> Bool { !atoms.isEmpty && subviews.count == atoms.count + 2 }

    private func compute(_ width: CGFloat, _ subviews: Subviews) -> STFold.WideChoice {
        let lh = style.lineBox
        let gap = STMeasure.width("a a", style) - 2 * STMeasure.width("a", style)
        let dot = STMeasure.width("·", style)
        let segs = atoms.indices.map { (i: Int) -> STFold.WideSeg in
            let probe = subviews[2 + i]
            let a = atoms[i]
            return STFold.WideSeg(
                base: probe.sizeThatFits(.unspecified).width, minContent: probe[STMinContentWidthKey.self],
                atoms: a, atomWidths: a.map { STMeasure.width($0.text, style) }, space: gap, dot: dot,
                hyphenCuts: STFold.hyphenCuts(atoms: a, signBeforeCurrency: true) { STMeasure.width($0, style) },
                system: { (w: CGFloat) -> (lines: Int, width: CGFloat) in
                    let size = probe.sizeThatFits(ProposedViewSize(width: w, height: nil))
                    return (max(1, Int((size.height / lh).rounded())), size.width)
                })
        }
        return STFold.wideChoice(segs, arrangement: arrangement, width: width, avoidOrphan: avoidOrphan) {
            max(1, Int((subviews[1].sizeThatFits(ProposedViewSize(width: width, height: nil)).height / lh).rounded()))
        }
    }

    private func choice(_ width: CGFloat?, _ subviews: Subviews, _ cache: inout Cache) -> STFold.WideChoice {
        guard shapeOK(subviews), let width, width.isFinite, width > 1 else { return .original(.oneLine) }
        let key = Int((width * 100).rounded())
        if let c = cache.memo[key] { return c }
        let c = compute(width, subviews)
        cache.memo[key] = c
        return c
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        guard shapeOK(subviews) else { return subviews.first?.sizeThatFits(proposal) ?? .zero }
        let pick = choice(proposal.width, subviews, &cache)
        return subviews[pick.isStacked ? 1 : 0].sizeThatFits(proposal)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        guard shapeOK(subviews) else {
            subviews.first?.place(at: bounds.origin, anchor: .topLeading, proposal: proposal)
            return
        }
        let pick = choice(bounds.width, subviews, &cache)
        let away = CGPoint(x: bounds.minX - Self.offscreen, y: bounds.minY)
        let p = ProposedViewSize(width: bounds.width, height: proposal.height)
        for (i, sv) in subviews.enumerated() {
            if i == (pick.isStacked ? 1 : 0) {
                sv.place(at: bounds.origin, anchor: .topLeading, proposal: p)
            } else {
                sv.place(at: away, anchor: .topLeading, proposal: i < 2 ? p : .unspecified)
            }
        }
    }

    func explicitAlignment(of guide: VerticalAlignment, in bounds: CGRect, proposal: ProposedViewSize,
                           subviews: Subviews, cache: inout Cache) -> CGFloat? {
        guard forwardsBaseline, shapeOK(subviews), guide == .firstTextBaseline || guide == .lastTextBaseline else { return nil }
        let pick = choice(bounds.width, subviews, &cache)
        let d = subviews[pick.isStacked ? 1 : 0].dimensions(in: ProposedViewSize(width: bounds.width, height: proposal.height))
        return bounds.minY + d[guide]
    }
}

// MARK: - 几行字叠在一起（每一行自己可能折成几行）

/// 一行一行叠起来的几段字（每一段自己可能折成几行，例：黑块大数右边的小字用「\n」隔开的几行）：整段的高 = 总行数 × 行盒高、向上取整到像素**一次**，
/// 和系统自己排的一个多行 `Text` 一样。每段各自取整再相加会比它高（mono 11 / 1.55：四行 68.5，两段各两行 34.5 + 34.5 = 69，窄屏上黑块多 0.5 点，
/// 底下的整屏往下低 1 像素；小屏第二轮收口 W9）。
/// 每个子视图占几行 = 它报的高 ÷ 行盒高四舍五入；都靠左摆，宽 = 最宽那一段的宽；首 / 末行基线取第一段的首行基线 / 最后一段的末行基线（同 `VStack`）。
struct STLineStackLayout: Layout {
    var lineBox: CGFloat
    var scale: CGFloat

    /// 一段报的高占几行（每一段的高是 n × 行盒高向上取整到像素，多出的不到一个像素，四舍五入回得去）。
    static func lineCount(height: CGFloat, lineBox: CGFloat) -> Int {
        guard lineBox > 0 else { return 1 }
        return max(1, Int((height / lineBox).rounded()))
    }

    /// `lines` 行的整段高：每行行盒高、整段向上取整到像素（同系统排的多行 `Text`）。
    static func height(lines: Int, lineBox: CGFloat, scale: CGFloat) -> CGFloat {
        guard scale > 0 else { return CGFloat(lines) * lineBox }
        return STFoldLayout.ceilToPixel(CGFloat(lines) * lineBox, scale: scale)
    }

    private func measure(_ subviews: Subviews, width: CGFloat?) -> [(lines: Int, size: CGSize)] {
        let p = ProposedViewSize(width: width, height: nil)
        return subviews.map { sv in
            let size = sv.sizeThatFits(p)
            return (Self.lineCount(height: size.height, lineBox: lineBox), size)
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let ms = measure(subviews, width: proposal.width)
        let lines = ms.reduce(0) { $0 + $1.lines }
        return CGSize(width: ms.map(\.size.width).max() ?? 0, height: Self.height(lines: lines, lineBox: lineBox, scale: scale))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var done = 0
        for (sv, m) in zip(subviews, measure(subviews, width: bounds.width)) {
            sv.place(at: CGPoint(x: bounds.minX, y: bounds.minY + CGFloat(done) * lineBox), anchor: .topLeading,
                     proposal: ProposedViewSize(width: bounds.width, height: nil))
            done += m.lines
        }
    }

    func explicitAlignment(of guide: VerticalAlignment, in bounds: CGRect, proposal: ProposedViewSize,
                           subviews: Subviews, cache: inout ()) -> CGFloat? {
        guard guide == .firstTextBaseline || guide == .lastTextBaseline, let first = subviews.first, let last = subviews.last else { return nil }
        let p = ProposedViewSize(width: bounds.width, height: nil)
        if guide == .firstTextBaseline { return bounds.minY + first.dimensions(in: p)[guide] }
        let ms = measure(subviews, width: bounds.width)
        let before = ms.dropLast().reduce(0) { $0 + $1.lines }
        return bounds.minY + CGFloat(before) * lineBox + last.dimensions(in: p)[guide]
    }
}

// MARK: - 理想宽的壳（ViewThatFits 判「放得下」用）

/// 只改「理想宽」（ViewThatFits 量的那一下，没给宽）：`extra` = 在里面那个视图的理想宽上多报这么多；`fixed` = 直接报这个数。
/// 真排版（给了宽）时原样透传，里面的视图和没套这层壳一模一样。
struct STIdealWidthShell: Layout {
    var extra: CGFloat = 0
    var fixed: CGFloat?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let s = subviews.first else { return .zero }
        let size = s.sizeThatFits(proposal)
        guard proposal.width == nil else { return size }
        return CGSize(width: fixed ?? size.width + extra, height: size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, anchor: .topLeading,
                              proposal: ProposedViewSize(width: bounds.width, height: bounds.height))
    }
}
