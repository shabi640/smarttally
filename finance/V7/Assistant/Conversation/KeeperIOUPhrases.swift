//
//  KeeperIOUPhrases.swift
//  finance · v7 AI 接口批 · 第二轮 N5 追加：规则层放手的那几种说法（RULINGS F7-28）
//
//  「AA，小李付的，我欠他 24」「先还小王 100」这类句子 —— 带「谁付的」、AA 里我欠别人、点名还某人钱 —— 掌柜引擎（规则 / 抽取）不认：
//  原来规则层会把前一句认成「问他借了 £24」的借入（`KeeperRules.borrowedFrom` 的「我欠 X 24」）、后一句认成一笔缺店的花销，
//  联网也一样（联网的掌柜同样先过规则），抽取那一跳（`ClaudeKeeperModel`）与端侧那一跳（`LiveKeeperModel`）的 schema 里也没有
//  「谁付的」「还哪一张欠条」这两格 —— 都只会认成借入 / 花销。所以在会话编排那一层先判：
//  · 联网 → 不过掌柜引擎，直接交给带工具的那条路（`propose_receipt` 带 `aa.paid_by` / `propose_iou` 的 `settle`，稿图 93 / 95）；
//  · 没联网 →「这句要联网才答得了」+「让掌柜联网」（RULINGS A4）。
//  ⛔ 不给规则新加这两种认法（F7-28）。判据只有这一处（`needsTools`），单测钉着它认的和不认的（现有规则能办的句子照旧走规则）：
//  · 别人付的：句子里有「X 付的 / 付了 / 垫的 / 垫了 / 先付 / 先垫 / 买的单」、X 不是我，并且带 AA / 欠 / 我那份 / 分摊这类词
//   （光说「星巴克付了 32」不算 —— 那是我在星巴克付了钱）；英文 "<X> paid" 同理（"I paid"、"paid me back" 不算）。
//  · AA 里我欠别人：「我欠」与 AA / 付的 / 垫 同句；英文 "I owe <X>" 与 split / paid 同句。
//  · 点名还某人钱（要办的、不是记一笔已经还了的）：句首「先还 / 再还 / 还清 / 还<名字> <数>」、句中「先还」「欠 X 的 … 还」（X 不是我）「X 的也还了」；
//    英文句首 "pay <X> back" / "pay back" / "pay off"、"pay <名字> <数> in full"（94 那颗追问贴纸的英文，第三轮 S5 加，见 `namedRepay`）。
//    「还了 200」「还了小王 200」「还给小王 200」「小李还了」（记一笔还款 / 收回）照旧走规则。
//
//  第三轮 S5 · RULINGS F9-48（做法同 F7-28，判据放在同一处 `needsTools`）：90 屏英文例句「This month's Tesco → Grocery」（与旧字
//  "Move this month's Tesco to Grocery"）原来被规则层当成问账（「点了店 + 时段」那一条接走，回「Grocery this month is £226.00 …」），
//  联不联网都到不了批量换店的确认小票。现在这类说法也不过掌柜引擎：
//  · 箭头（`→` `->` `=>`）把前后两段连起来、两段挨着箭头的都是字（「This month's Tesco → Grocery」「Tesco -> 日用」）；
//  · 英文句首 "move … to …"、不带金额、不是指着一张的（"Move this month's Tesco to Grocery"）。
//  不算（照旧走规则）：挨着箭头的有一头是数（「4.50 → 45」改数、"budget → 1000" 设额度，1.0 的规则认这两种）；
//  指着一张的 "move that one to Food" / "move the last one to yesterday"（规则的换店 / 改日子认得，判据同 `KeeperRules.pointsAtOneReceipt`）；
//  带金额的 "Move the £18.40 Uber to Transport" / "move 50 to savings"（1.0 的单笔改 / 金库那一路）。中文「这个月 Tesco 都改成日用」不在其中，行为不变。
//  ⛔ 同样不给规则新加认法。
//
//  第三轮 S5 收尾（总控 11-12 晚；做法同上，判据还是这一处）：
//  · RULINGS F10-76（用户选「规则放手」）：英文「I owe + 名字 + 数」（"I owe Li 24"、"I owe Wang £300"，可带 please；数前的币种写法同下面的
//    pay … in full）一律放手 —— 原来规则（`KeeperRules.borrowedFrom`）把聊天空页的英文例句 "I owe Li 24" 记成借入。
//    不收：没名字的 "I owe 24"、"Li owes me 24"、过去式 "I owed …"（记一笔）、代词 "I owe him 24"（不是名字）、两个词的名字（"I owe Mr Li 24"）、
//    中文「我欠小李 24」（不带 AA / 付的 / 垫，用户没问，照旧由规则记成借入，F7-28 的线）。
//  · 问日子归属（照 F7-28 / F9-48 / F10-76 同类推：聊天空页新例句「半夜 1 点记的账算哪天」/ "1 am receipt: which day"，没联网时规则把
//    「1 点」/ "1 am" 当成一个数、先问「记一笔，还是问一下？」）：中文句子里有「算哪天 / 算哪一天 / 算在哪天」、英文句子里有 "which day" 的放手。
//    不收（照旧走规则）：「星巴克 32 算昨天的」这类说定了哪天的记账句、「半夜记的账为什么算昨天」（问为什么，原来就落「这句要联网才答得了」）、
//    "Why is 1 am yesterday"、「哪天发工资」「工资什么时候到」。
//  ⛔ 照旧不给规则新加认法。
//
//  第四轮 W1b（审查清单 B5；这道判据没联网那条路也用 —— `handleOnDevice` 命中就回「这句要联网才答得了」）：
//  · 句首「还 + 名字 + 数」收紧：「还」后面是「又」那一类动词（「还买了水 3 块」「还吃了碗面 18」）、或是贷款 / 卡（「还房贷 5000」「还信用卡 2000」）的不算 ——
//    改前它们一律放手，没联网的人一笔普通开销被挡在「要联网」后面。
//  · 别人付的补一种：「X 帮我 / 替我 + 付 / 垫」（「小李帮我垫了 24」），不要求 AA / 欠这类词；反过来「我在星巴克付了 32，AA」里付钱的是我，⛔ 不再算别人付的。
//

import Foundation

enum KeeperIOUPhrases {

    /// 这句要不要绕过掌柜引擎、交给带工具的那条路。
    static func needsTools(_ text: String) -> Bool {
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "’", with: "'")
        guard !s.isEmpty else { return false }
        return someoneElsePaid(s) || oweInSplit(s) || namedRepay(s) || arrowOrMove(s) || iOweNamed(s) || asksWhichDay(s)
    }

    /// 题 529 A：没联网时这句是「别人替你付」的 ⇒ 会话回「在钱庄 · 借还记一张欠条…」那两句（`KeeperCopy.paidByOther`），不再回「这句要联网才答得了」。
    /// 两道都要过：放手的判据 `someoneElsePaid`（规整空白与撇号和 `needsTools` 一样；它对「垫」字很松，「替小王垫付了 120」= 我替别人垫的也会中）
    /// 再加 Siri 那边同一个精确判据 `SiriSentenceJudge.isPaidForYou`（只认真的是别人替你付）；只中前一道的照旧回「这句要联网才答得了」。联网时一个字不动。
    static func paidByOther(_ text: String) -> Bool {
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "’", with: "'")
        return !s.isEmpty && someoneElsePaid(s) && SiriSentenceJudge.isPaidForYou(s)
    }

    // MARK: - 「X → Y」/ move … to …（第三轮 S5 · RULINGS F9-48）

    /// 换店的那两种说法：箭头连起两段字、英文句首 "move … to …"（不带金额、不是指着一张的）。
    static func arrowOrMove(_ s: String) -> Bool {
        // 挨着箭头的两边都是字（含中文、撇号 / 引号 / 括号收尾的名字）；「4.50 → 45」「budget → 1000」有一边是数，不算。
        if hit(#"[\p{L}'"”」)\]]\s*(?:→|->|=>)\s*[\p{L}'"“「(\[]"#, s) { return true }
        if hit(#"(?i)^\s*(?:please\s+)?move\s+\S.*?\s+to\s+\S"#, s),
           KeeperRules.amounts(s).isEmpty, !KeeperRules.pointsAtOneReceipt(s) { return true }
        return false
    }

    // MARK: - 「I owe + 名字 + 数」（第三轮 S5 收尾 · RULINGS F10-76）

    /// 英文句首 "I owe <一个名字> <数>"（数前可带币种）。代词不算名字。
    static func iOweNamed(_ s: String) -> Bool {
        hit(#"(?i)^\s*(?:please\s+)?i\s+owe\s+(?!(?:you|him|her|them|it|me|us)\b)[\p{L}'\-]+\s+(?:[A-Za-z]{1,2}\$|[£$€¥₩₹]|[A-Za-z]{3}\s)?\s?\d"#, s)
    }

    // MARK: - 问日子归属（第三轮 S5 收尾，照 F10-76 同类推）

    /// 「…记的账算哪天 / 算哪一天 / 算在哪天」、英文 "… which day"。
    static func asksWhichDay(_ s: String) -> Bool {
        hit(#"算(?:在)?哪(?:一)?天"#, s) || hit(#"(?i)\bwhich\s+day\b"#, s)
    }

    // MARK: - 别人付的

    static let splitWords = #"(?:AA|aa|Aa|分摊|平摊|均摊|平分|欠|我那份|我的那份|垫)"#

    static func someoneElsePaid(_ s: String) -> Bool {
        // 中文：「小李付的」「小李先垫了」「是小李买的单」……付钱的那位不是我。
        for name in captures(#"([\p{Han}A-Za-z]{1,6}?)(?:先)?(?:付的|付了|垫的|垫了|垫上|买的单)"#, s) {
            let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
            // 第四轮 W1b（清单 B5「帮我 / 替我 + 付 / 垫 算别人付的」）：「小李帮我垫了 24」「小李替我付了午饭 30」——付钱的是小李、我欠他；
            // 改前切出来的「小李帮我」以「我」结尾被跳过，落成一笔普通开销 + 报销贴纸（没联网）/ 多少钱？。不要求 AA / 欠这类词。
            if n.hasSuffix("帮我") || n.hasSuffix("替我") {
                let payer = String(n.dropLast(2))
                if payer.isEmpty || !(payer.hasPrefix("我") && meIsTheSubject(payer)) { return true }
                continue
            }
            if n.hasSuffix("我") || n.hasSuffix("我自己") || n == "自己" { continue }
            // W1b（对方第 42 句「我在星巴克付了 32，AA」）：切出来的是「我在星巴克」—— 付钱的是我（我 + 在 / 去 / 帮…），⛔ 不是别人付的。
            if meIsTheSubject(n) { continue }
            if hit(splitWords, s) { return true }
        }
        // 英文："Li paid"（不算 "I paid"、"we paid"、"… paid me back"、"paid back"）。
        for name in captures(#"(?i)\b([A-Za-z'\-]+)\s+paid\b(?!\s+(?:me\s+)?back\b)"#, s) {
            if ["i", "we", "me", "you", "and", "split", "already", "just", "has", "had"].contains(name.lowercased()) { continue }
            if hit(#"(?i)\b(?:split|aa|owe|my share|share)\b"#, s) { return true }
        }
        return false
    }

    /// 切出来的「付钱的人」其实是我：「我」本身、或「我 + 在 / 去 / 帮 / 已经…」开头（「我在星巴克」「我帮小李」）。「我妈」「我老婆」不算（那是别人）。
    static func meIsTheSubject(_ n: String) -> Bool {
        n == "我" || hit(#"^我(?:们|在|去|到|帮|替|给|来|已经|刚|今天|昨天|自己|先|也|都|就|又|还|跟|和|从|用)"#, n)
    }

    // MARK: - AA 里我欠别人

    static func oweInSplit(_ s: String) -> Bool {
        if s.contains("我欠"), hit(#"(?:AA|aa|付的|垫|分摊|平摊|均摊|平分)"#, s) { return true }
        if hit(#"(?i)\bi owe\b"#, s), hit(#"(?i)\b(?:split|aa|paid)\b"#, s) { return true }
        return false
    }

    // MARK: - 点名还某人钱

    static func namedRepay(_ s: String) -> Bool {
        var head = s
        for lead in ["帮我", "我要", "我想", "我"] where head.hasPrefix(lead) { head = String(head.dropFirst(lead.count)) }
        // 句首「先还 / 再还 / 还清」、「还<名字>」（不是「还了 / 还给 / 还款」，那是记一笔已经还了的）。
        if hit(#"^\s*(?:先|再)还"#, head) { return true }
        if hit(#"^\s*还清"#, head) { return true }
        // 「还小王 100」：「还」后面紧跟一个名字再跟数（「还有 3 张」「还剩 200」「还欠谁钱」不算）。
        // 第四轮 W1b（清单 B5「还 … 要对方是钱庄里有欠条的人」）：「还买了水 3 块」「还吃了碗面 18」的「还」是「又」，「还房贷 5000」「还信用卡 2000」
        // 还的是贷款 / 卡 —— 都不是点名还人钱（改前一律放手：没联网的人看到「这句要联网才答得了」）。这里不读库（没联网那条路的调用方不给名单），
        // 照「名字的样子」判：「还」后面那一截以「又」那一类动词开头（`KeeperRules.againVerbs`）、或者是贷款 / 卡（`KeeperRules.debtObjects`）就不算。
        // 联网时它们照旧交工具循环（`KeeperHandoff` 的方向词「还」接住，「还花呗」另补了一条）。
        if let name = captures(#"^\s*还([\p{Han}A-Za-z]{1,6}?)\s*[£$€¥]?\d"#, head).first,
           let first = name.first, !"了给款钱账有剩是要没在能可差欠".contains(first),
           !hit("^(?:" + KeeperRules.againVerbs + ")", name), !hit("^(?:" + KeeperRules.debtObjects + ")", name) { return true }
        // 句中：「小王那张先还一部分」「欠小李的 24 也还了」「小李的也还了」。
        if s.contains("先还") { return true }
        if captures(#"欠([\p{Han}A-Za-z]{1,6}?)的.*还"#, s).contains(where: { !$0.hasPrefix("我") }) { return true }
        if hit(#"的也还了"#, s) { return true }
        // 英文："Pay Wang back 100"、"Pay back the 24 I owe Li"、"Pay off Wang £300"（"paid Wang back 200" 是记一笔，照旧）。
        if hit(#"(?i)^\s*(?:please\s+)?pay\s+(?:back|off)\b"#, s) { return true }
        if hit(#"(?i)^\s*(?:please\s+)?pay\s+(?!me\b)[A-Za-z'\-]+\s+(?:back|off)\b"#, s) { return true }
        // "Pay Wang £300 in full"：94 那颗追问贴纸的英文（新稿 i18n-en-7「还清小王 #」；第三轮 S5，总控 11-12 插话），同中文「还清小王 £300」。
        // 只认「pay + 一个名字 + 数 + in full」；不带数的 "Pay Wang in full" 没收（稿图和贴纸都带数，S5-NOTES 记着）。
        // 数前面的币种照 `STMoney.symbol` 的几种写法：£ $ € ¥ ₩ ₹、HK$ / A$ / C$、没有符号的三字母码加空格（"CHF 24"）。
        if hit(#"(?i)^\s*(?:please\s+)?pay\s+(?!me\b|back\b|off\b)[\p{L}'\-]+\s+(?:[A-Za-z]{1,2}\$|[£$€¥₩₹]|[A-Za-z]{3}\s)?\s?\d[\d,]*(?:\.\d+)?\s+in\s+full\b"#, s) { return true }
        return false
    }

    // MARK: - 小件

    static func hit(_ pattern: String, _ s: String) -> Bool {
        s.range(of: pattern, options: .regularExpression) != nil
    }

    /// 第一个捕获组的每一次命中。
    static func captures(_ pattern: String, _ s: String) -> [String] {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = s as NSString
        return re.matches(in: s, range: NSRange(location: 0, length: ns.length)).compactMap { m in
            guard m.numberOfRanges > 1, m.range(at: 1).location != NSNotFound else { return nil }
            return ns.substring(with: m.range(at: 1))
        }
    }
}
