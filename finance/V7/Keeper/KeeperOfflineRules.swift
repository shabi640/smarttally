//
//  KeeperOfflineRules.swift
//  PayLog · v7 掌柜 · 第五批 W16（RULINGS H5-110 ①–⑩ 里要新判据的几件）
//
//  只给没联网那条路（`KeeperRulesScope.full`）用的几个纯函数；联网那一档与放手的闸（`KeeperHandoff`）一个字不动、不调这里。
//  · ① `repaysACard`：「还信用卡 / 花呗 / 白条 / 借呗」—— 回「这句要联网才答得了」、不写库（房贷车贷照旧记成开销，`KeeperRules.repaysADebtObject`）。
//  · ② `itemSegments` / `segment(for:in:)`：一句话里两笔，点了贴纸之后找回那个数所在的那一截（「午饭 15，咖啡 3.5」点 £15 ⇒「午饭 15」）。
//  · ③ `yenAmountText` / `yenAnswer` / `yenRewritten`：只写了 ¥ 时问「日元还是人民币？」、答了把 ¥ 换成那一种的币种码再交给 1.0。
//  · ⑤ `saysMoneyFromAPerson`：「200 from Mum」这类「from + 人」—— 回「这句要联网才答得了」、⛔ 不加「from + 人 = 进账」的认法。
//  · ⑩ `isBankHelpQuestion`：带钱庄字眼的帮助题 —— 只留问数 / 人 / 时间的（判据照 4e1ed3e6 那版闸里的 `asksForBankFigures` / `asksAboutTheApp` /
//    `asksHowOrWhy`，W1b-NOTES 第 14.1 节「先前那一版」；那一版只管过联网的闸，84db3f2d 起闸改成整句比对。这里抄的是没联网用的一份，闸不受影响）。
//  每条量过的例句与反例在 `W16OfflineRulesTests`。
//

import Foundation

enum KeeperOfflineRules {

    // MARK: ① 还信用卡 / 花呗 / 白条 / 借呗

    /// 还的是卡这一类（不是房贷车贷）：刷卡时已经一笔一笔记过的话，还卡这一笔再记一次就重复了（W1b-NOTES §9 第 2 条）。
    static let cardObjects = #"信用卡|花呗|借呗|白条"#
    static let cardRepayZH = #"还(?:了)?(?!在|是|有|要|没|用|刷|拿)[^，,。！？?!\d]{0,6}?(?:"# + cardObjects + #")|(?:"# + cardObjects + #")\s*(?:的)?\s*(?:还款|还了|还清)"#
    static let cardRepayEN = #"\b(?:pay|paid|paying|repay|repaid|repaying|clear|cleared|settle|settled)\s+(?:off\s+)?(?:my\s+|the\s+)?credit\s*cards?\b|\bcredit\s*cards?\s+(?:bill|repayment|payment|balance)\b"#

    static func repaysACard(_ text: String) -> Bool {
        KeeperRules.hit(cardRepayZH, text, caseInsensitive: false) || KeeperRules.hit(cardRepayEN, text)
    }

    // MARK: ② 一句话里两笔

    /// 一句话切成「一笔一截」：先按分隔符（，,、；; / 和 / and / then / plus）切，每一截恰好一个数才算；切不成再按「数之后」切。
    /// 每一截除了数、币种和量词之外还得有字（「咖啡 3 块 5」切出来的「块 5」不是一笔 ⇒ 整句不算两笔）。不到两截 ⇒ 空。
    static func itemSegments(_ text: String) -> [(text: String, amount: Double)] {
        if let segs = items(split(text)), segs.count >= 2 { return segs }
        let ns = text as NSString
        let spans = LedgerSentenceRules.amountCandidateSpans(in: text)
        guard spans.count >= 2 else { return [] }
        var parts: [String] = []
        var start = 0
        for (i, span) in spans.enumerated() {
            let end = i == spans.count - 1 ? ns.length : span.range.location + span.range.length
            parts.append(ns.substring(with: NSRange(location: start, length: end - start)))
            start = end
        }
        return items(parts).flatMap { $0.count >= 2 ? $0 : nil } ?? []
    }

    /// 点的那个数落在哪一截（恰好一截对得上才算）。
    static func segment(for amount: Double, in text: String) -> String? {
        let hits = itemSegments(text).filter { abs($0.amount - amount) < 0.005 }
        return hits.count == 1 ? hits[0].text : nil
    }

    private static let separatorPattern = #"[，,、；;／/]|\s*(?:和|还有|然后|另外|再加|加上)\s*|\s+(?:and|then|plus|also)\s+"#

    private static func items(_ raw: [String]) -> [(text: String, amount: Double)]? {
        var out: [(text: String, amount: Double)] = []
        for part in raw {
            let trimmed = trim(part)
            guard !trimmed.isEmpty else { continue }
            let values = KeeperRules.amounts(trimmed)
            guard values.count == 1, hasWords(trimmed) else { return nil }
            out.append((trimmed, values[0]))
        }
        return out
    }

    /// 按分隔符切（先换成同一个记号再切：`components(separatedBy:)` 只认字面）。
    static func split(_ text: String) -> [String] {
        KeeperRules.replacing(separatorPattern, in: text, with: "\u{1F}").components(separatedBy: "\u{1F}")
    }

    private static func trim(_ s: String) -> String {
        var t = s.trimmingCharacters(in: CharacterSet(charactersIn: " 　，,、；;。.!！"))
        t = KeeperRules.replacing(#"^(?:和|还有|然后|另外|and|then|plus|also)\s+"#, in: t, with: "")
        return t.trimmingCharacters(in: .whitespaces)
    }

    /// 除了数、币种、量词之外还有字。
    private static func hasWords(_ s: String) -> Bool {
        var rest = s
        for token in LedgerSentenceRules.amountCandidates(in: rest).map(\.token) { rest = rest.replacingOccurrences(of: token, with: " ") }
        rest = KeeperRules.replacing(#"块钱|块|元钱|元|英镑|镑|毛|角|杯|个|[£$€¥￥×xX\d.,\s]|\b(?:p|each|quid|pounds?|bucks|gbp|usd|eur|cny|jpy)\b"#, in: rest, with: "")
        return rest.range(of: #"\p{L}"#, options: .regularExpression) != nil
    }

    // MARK: ③ 只写了 ¥

    private static let yenAmountPattern = #"[¥￥]\s*(\d[\d,]*(?:\.\d+)?)|(\d[\d,]*(?:\.\d+)?)\s*[¥￥]"#

    /// ¥ 贴着的那个数，照原样（「拉面 ¥1180」⇒「1180」）。
    static func yenAmountText(_ text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: yenAmountPattern),
              let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        for i in 1...2 where m.range(at: i).location != NSNotFound {
            if let r = Range(m.range(at: i), in: text) { return String(text[r]) }
        }
        return nil
    }

    /// 答的是日元还是人民币（点贴纸「¥ 日元」「¥ 人民币」，或自己打「日元」「人民币」「yen」「RMB」…）。整句只有这一样才算。
    static func yenAnswer(_ text: String) -> String? {
        let t = text.trimmingCharacters(in: CharacterSet(charactersIn: " 　。.!！"))
        if KeeperRules.hit(#"^\s*[¥￥]?\s*(?:日元|日币|日圆|円|日本円|yen|jpy|japanese\s+yen)\s*(?:吧|的)?\s*$"#, t) { return "JPY" }
        if KeeperRules.hit(#"^\s*[¥￥]?\s*(?:人民币|人民幣|元|rmb|cny|yuan|renminbi|chinese\s+yuan)\s*(?:吧|的)?\s*$"#, t) { return "CNY" }
        return nil
    }

    /// 把 ¥ 换成答的那一种的币种码再交给 1.0（「拉面 ¥1180」+ JPY ⇒「拉面 1180 JPY」）。
    static func yenRewritten(_ text: String, code: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: yenAmountPattern) else { return text }
        let range = NSRange(text.startIndex..., in: text)
        guard let m = regex.firstMatch(in: text, range: range) else { return text }
        let number = (1...2).lazy.compactMap { i -> String? in
            guard m.range(at: i).location != NSNotFound, let r = Range(m.range(at: i), in: text) else { return nil }
            return String(text[r])
        }.first ?? ""
        return (text as NSString).replacingCharacters(in: m.range, with: "\(number) \(code)")
    }

    // MARK: ⑤ from + 人

    /// 家里人 / 身边的人（「from + 这些」多半是进账；规则不认进账 ⇒ 回要联网）。
    static let personWords = #"mum|mom|mummy|mommy|mother|mam|dad|daddy|father|parents|grandma|granny|gran|nan|nana|grandpa|grandad|granddad|sister|sis|brother|bro|aunt|auntie|aunty|uncle|cousin|wife|husband|hubby|partner|boyfriend|girlfriend|bf|gf|fiance|fiancee|son|daughter|friend|mate|flatmate|roommate|housemate|boss|colleague|neighbour|neighbor|in-laws?"#

    /// 「200 from Mum」「got 50 from my brother」「£20 from Tom」（Tom 是钱庄里的人）：from 后面是人、不是「Mum's 店」那种所有格。
    /// `people` = 钱庄里欠条上的人（只在句子带 from 时才取）。
    static func saysMoneyFromAPerson(_ text: String, people: () -> [String]) -> Bool {
        guard KeeperRules.hit(#"\bfrom\b"#, text) else { return false }
        if KeeperRules.hit(#"\bfrom\s+(?:my\s+|the\s+|our\s+)?(?:"# + personWords + #")\b(?!\s*'s|'s)"#, text) { return true }
        let names = people().filter { !$0.isEmpty }
        guard !names.isEmpty else { return false }
        let alternation = names.map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|")
        return KeeperRules.hit(#"\bfrom\s+(?:"# + alternation + #")\b(?!\s*'s|'s)"#, text)
    }

    // MARK: ⑩ 钱庄的帮助题

    /// 问数 / 人 / 时间（照 4e1ed3e6 `KeeperHandoff.bankFigureZH` / `bankFigureEN`）。
    static let bankFigureZH = #"多少|几|谁|哪些|哪几|什么时候|哪天|何时|还了(?:吗|没)|还清了(?:吗|没)|还钱了(?:吗|没)|(?<!存)到了(?:吗|没)|到没到|回来了(?:吗|没)|还差|进度"#
    static let bankFigureEN = #"\bhow (?:much|many|close|far)\b|\bwho(?:m|se)?\b|\bwhich\b|\bwhen\b|\bshow\b|\blist\b|\bdate\b|\bnext (?:pay ?day|salary|pay ?(?:check|cheque))\b|^\s*(?:income|ious?|vault|savings|claims?|salary|wages)\b[^?]{0,60}\?\s*$"#
    /// 问 App 怎么用、能不能、算不算、在哪、什么意思（照 4e1ed3e6 `appHelpZH` / `appHelpEN` / `bankYesNoKept`）。
    static let appHelpZH = #"能不能|能否|可不可以|可以|会不会|算不算|是不是|在哪|哪里|哪儿|从哪|去哪|什么意思|是什么|哪个|怎么|怎样|如何|包括|包含|算进|算在|计入|自动|小组件|主屏|快捷指令|读屏|筛选|搜索|迁移|升级|旧版|显示|章|贴纸|备注|图片|这笔|那笔|这张|那张|能[^，,。？?！!]{0,14}吗|会[^，,。？?！!]{0,16}吗|算[^，,。？?！!]{0,12}吗"#
    static let appHelpEN = #"^\s*(?:can|could|will|would|should|do|does|did|is|are|was|were|has|have|if|may|might)\b|\b(?:where|what does|what do|what happens|how do|how does|how to|how can|mean|means|meaning|widgets?|stamps?|shortcuts?|siri|filter|search|stickers?|image|auto\w*|import\w*|migrat\w*|include[sd]?|including|count toward)\b"#
    static let bankYesNoKept = #"还了吗|还清了吗|还钱了吗|(?<!存)到了吗|回来了吗|报了吗"#

    static func asksForBankFigures(_ s: String) -> Bool {
        KeeperRules.hit(bankFigureZH, s, caseInsensitive: false) || KeeperRules.hit(bankFigureEN, s)
    }

    static func asksAboutTheApp(_ s: String) -> Bool {
        if KeeperRules.hit(appHelpZH, s, caseInsensitive: false) || KeeperRules.hit(appHelpEN, s) { return true }
        return KeeperRules.hit(#"吗"#, s, caseInsensitive: false) && !KeeperRules.hit(bankYesNoKept, s, caseInsensitive: false)
    }

    /// 问「怎么办 / 为什么」（照 4e1ed3e6 `asksHowOrWhy`）。
    static func asksHowOrWhy(_ s: String) -> Bool {
        KeeperBankRules.asksHowTo(s) || KeeperRules.hit(#"为什么|为啥|干嘛|凭什么|\bwhy\b"#, s)
    }

    /// 是非问里问某个人欠不欠的（「Does Sam owe me anything?」「阿明还欠我钱吗」）：问的是人，照旧由规则答（「欠条还在吗」不算）。
    static let owesYesNoZH = #"欠(?!条)[^，,。？?！!]{0,6}吗"#
    static let owesYesNoEN = #"^\s*(?:does|did|do|is|was)\s+(?!the\b|it\b|this\b|that\b|my\b)[\p{L}'\-]+\s+(?:still\s+)?(?:owe|owes|owing)\b"#

    /// 钱庄规则认得、却是帮助题的那一句（「钱庄能删掉吗？」「欠条能写备注吗？」「怎么记欠条」，以及把词当成人名的「AA的欠条算章吗？」
    /// 「Does the total include money I lent out?」）：没联网回「这句要联网才答得了」。
    /// 判法：问「怎么办 / 为什么」，或问 App 能不能 / 算不算 / 在哪（`asksAboutTheApp`）而又不是问数 / 人 / 时间（`asksForBankFigures`）；
    /// 问某个人欠不欠的是非问不算（除非又说到 App 的东西）。「怎么样」不算问怎么办（「钱庄怎么样」照旧摆钱庄的数）；不带问法的「欠条」「钱庄」照旧答。
    static func isBankHelpQuestion(_ text: String) -> Bool {
        let s = KeeperRules.replacing(#"怎么样|怎样了"#, in: KeeperHandoff.normalized(text), with: " ")
        if asksHowOrWhy(s) || mentionsAppFeature(s) { return true }
        // 是非问里问某个人欠不欠的照旧答（排在「说到 App 的东西」之后：「删 AA 那笔会把朋友欠我的也删掉吗？」是帮助题）。
        if KeeperRules.hit(owesYesNoZH, s, caseInsensitive: false) || KeeperRules.hit(owesYesNoEN, s) { return false }
        return asksAboutTheApp(s) && !asksForBankFigures(s)
    }

    /// 说到 App 的东西 / 操作的（小组件、主屏、章、自动、图片、旧版、删、改、隐藏、记在哪天、这笔…）：就算带了「多少 / 几 / 什么时候 / who」
    /// 也是在问 App 怎么办（「删掉会收回几个章？」「金库下次自动存是什么时候」「Widget showing who owes me」）。
    /// 这几种是第一趟跑 `W1bWin028Tests.bankHelp` 104 句时还摆数的 18 句里量出来的（`W16OfflineEngineTests.bankHelpQuestionsNeedTheCloudOffline`）。
    static let appFeatureZH = #"小组件|主屏|章|自动|图片|旧版|迁移|删|改|隐藏|归档|规则|记在哪|这笔|那笔"#
    static let appFeatureEN = #"\b(?:widgets?|stamps?|images?|old app|hide|archive\w*|edit\w*|delet\w*|chang\w*|updat\w*|move|learn\w*|rules?|include[sd]?|can i ask)\b"#

    static func mentionsAppFeature(_ s: String) -> Bool {
        KeeperRules.hit(appFeatureZH, s, caseInsensitive: false) || KeeperRules.hit(appFeatureEN, s)
    }
}
