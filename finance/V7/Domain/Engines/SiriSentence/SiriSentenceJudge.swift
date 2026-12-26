//
//  SiriSentenceJudge.swift
//  finance · v7 引擎（1.1「Siri 一句话记账」老路：三种新的不记 + 「垫」读人；所有者 2026-12-06 / 12-15：RULINGS 第 171、202–204、210 条）
//
//  一句话记账（Siri / 快捷指令 `LogSentenceIntent`）的判据是 1.0 留下的（`finance/Services/LedgerSentenceSchema.swift`，⛔ 一字不动）。
//  v7 里它通到的去处变了：AA 要建欠条、存钱要挂金库目标、替朋友垫的钱不是公司报销，一句话都做不到 ⇒ 这一层在 **v7 一侧**改读法：
//  只读调用 `LedgerSentenceRules` 现成的函数和词表（`splitPolarity`、`kind(for:)`），新判据全写在这个文件里；
//  1.0 那批审计语料单测（如「替同事垫付了 120 午饭 她说转我」= 报销）照旧绿。
//
//  两件事，都是纯函数（`perform()` 没有单测能跑，拼回话、判拒绝都抽在这里）：
//  ① `notLogged`：三种**不记**（AA、存钱、别人替你付），回一句下一步；排在 `LedgerSentenceRules.refusal(for:)` 之后、内地那道闸之前。
//     先后：AA → 存钱 → 别人替你付（「我先垫了 120，AA」听 AA；「和小王 AA 了 100，我出 50」听 AA，「好几个数」是抽取之后才判的）。
//  ② `frontedForName` / `readingFrontedFor`：「帮 / 替 X 垫（付）」读出 X ⇒ 记成借给 X 的欠条（Siri 和没联网的掌柜共用这一个函数）。
//     X 是公司 / 单位 / 老板 / 领导 / 财务 / 报销（英文 work / office / company / boss / expenses / claim）或句里说到这些词 ⇒ 不读，照旧报销；
//     只说「垫了」（「我先垫了 120」）没有 X ⇒ 照旧报销。
//
import Foundation

enum SiriSentenceJudge {

    // MARK: ① 三种不记

    enum NotLogged: String, Equatable, Sendable, CaseIterable {
        /// AA / 分摊（文120）。
        case split
        /// 存钱（文121 = `KeeperCopy.elsewhere(.vault)`）。
        case savings
        /// 别人替你付（文126）。
        case paidForYou
    }

    /// 这句话属于哪一种「不记」；nil = 不属于，往下照旧。
    static func notLogged(_ utterance: String) -> NotLogged? {
        let text = utterance.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        // AA：读 1.0 带方向的那一份（「这顿不分摊」读成 false、不拦）。
        if LedgerSentenceRules.splitPolarity(text) == true { return .split }
        if isSavings(text) { return .savings }
        if isPaidForYou(text) { return .paidForYou }
        return nil
    }

    /// 这一种不记的回话（纯静态，单测入口）。
    static func text(_ kind: NotLogged, lang: String = AppLanguage.current) -> String {
        switch kind {
        case .split:
            return L("AA 请回 App 记：在钱庄 · 借还记一张欠条，选「AA 一顿饭」；也可以跟掌柜说「4 个人 AA 96」。",
                     "Log splits in the app: in Bank · IOUs, start a New IOU and pick Split a meal, or tell the Keeper “4 people split 96”.",
                     lang)
        case .savings:
            return KeeperCopy.elsewhere(.vault, lang)
        case .paidForYou:
            return L("别人替你付的请回 App 记：在钱庄 · 借还记一张欠条，选「AA 一顿饭」，谁付的选「别人付的」。",
                     "Log what someone paid for you in the app: in Bank · IOUs, start a New IOU, pick Split a meal, then set Paid by to someone else.",
                     lang)
        }
    }

    /// 存钱 = 1.0 词表认成存入存钱目标（`kind(for:) == .savingsDeposit`），**但**往储值卡 / 某张卡里放钱不算
    /// （「存了 200 到健身卡」是充值一类，题 373 A：照旧当普通花销，确认框上看得到金额）。
    static func isSavings(_ text: String) -> Bool {
        guard LedgerSentenceRules.kind(for: text) == .savingsDeposit else { return false }
        return !namesACardAsDestination(text)
    }

    /// 钱放进一张「卡」里：中文「到 / 进 / 入 / 往 + 几个字 + 卡」、英文「to / onto / into / on + … card」。
    /// 银行卡一类（储蓄卡、信用卡、借记卡、银行卡）不算储值卡，先抹掉再判。
    static func namesACardAsDestination(_ text: String) -> Bool {
        var s = text
        for bank in ["储蓄卡", "信用卡", "借记卡", "银行卡"] { s = s.replacingOccurrences(of: bank, with: "") }
        if s.range(of: #"(?:到|进|入|往)\s*[^\s,，.。;；!！?？0-9]{0,8}卡"#, options: .regularExpression) != nil { return true }
        if s.range(of: #"(?i)\b(?:to|onto|into|on)\s+(?:(?:my|the|a|his|her|our)\s+)?[\p{L}' -]{0,24}?\bcard\b"#,
                   options: .regularExpression) != nil,
           s.range(of: #"(?i)\b(?:bank|credit|debit)\s+card\b"#, options: .regularExpression) == nil { return true }
        return false
    }

    /// 别人替你付（RULINGS 203；2026-12-16 补，戊）：方向和「垫」相反（是你欠 X），漏了会落到 1.0 的「垫」= 报销、记成别人欠我。
    /// 中文三族（`isChinesePaidForYou`）：① 帮 / 替 / 给 + 我 / 我们 / 咱们 + 垫（含繁体）；② 「付」只跟在 帮 / 替 + 我（们）后面；③ 人 + 副词 + 垫（小王先垫了、我老公垫的、让小王垫了）。
    /// 英文（`isEnglishPaidForYou`）：「X fronted / paid / covered / got / picked up … for me / us / my … / our …」「X covered me / us / my …」，
    /// X 不能是 I / we，也不能是 just / yesterday / lunch 这类词；宾语是 us / our / my 时 X 还得是 he / she / they / someone、亲友称呼、或不在词表里的大写名字。
    /// 「我帮 X 垫」不算（那是 `frontedForName` 的事）。
    static func isPaidForYou(_ text: String) -> Bool {
        isChinesePaidForYou(text) || isEnglishPaidForYou(text)
    }

    // MARK: ①' 别人替你付 · 中文

    /// 「垫」字后面接这些字是别的词（床垫 / 垫子 / 垫底 / 垫脚 / 垫肩 …）。
    private static let zhNotFrontedNext = "子底脚肩背板高圈片被料枕层纸布鞋"
    /// 「垫 / 垫付」（含繁体），后面不是上面那些字。
    private static let zhFrontVerb = "(?:垫付|墊付|垫|墊)(?![\(zhNotFrontedNext)])"
    private static let zhFrontAdverbs = "(?:先|都|全|又|已经|已經|刚刚|剛剛|刚才|剛才|刚|剛|就|还|還|也|昨天|今天|前天|早上|中午|晚上|上午|下午|当时|當時|之前)"
    /// 常见姓（简繁），前面带 小 / 老 / 阿 才当人。⛔ 没放「费、钱、吃」：「小费 / 小钱 / 小吃」不是人。
    static let commonSurnames =
        "王李张張刘劉陈陳杨楊黄黃赵趙吴吳周徐孙孫马馬朱胡郭何高林罗羅郑鄭梁谢謝宋唐许許韩韓冯馮邓鄧曹彭曾肖萧蕭田董袁潘于蒋蔣蔡余杜叶葉程苏蘇魏吕呂丁任沈姚卢盧姜崔钟鍾谭譚陆陸汪范金石廖贾賈夏韦韋付方白邹鄒孟熊秦邱江尹薛闫閆段雷侯龙龍史陶黎贺賀顾顧毛郝龚龔邵万萬严嚴覃武戴莫孔向汤湯"
    /// 亲友称呼（两个字以上的；单个字的哥姐弟妹爸妈只在前面有「我 / 我的」时才算，见 `zhPersonPattern`）。
    private static let zhRelations = [
        "男朋友", "女朋友", "男朋友們", "女朋友們", "同事", "朋友", "室友", "舍友", "同学", "同學", "同屋", "老公", "老婆", "丈夫", "妻子", "爱人", "愛人", "对象", "對象",
        "爸妈", "爸媽", "爸爸", "妈妈", "媽媽", "哥哥", "姐姐", "弟弟", "妹妹", "姐妹", "兄弟", "男友", "女友", "闺蜜", "閨蜜", "邻居", "鄰居", "亲戚", "親戚",
        "爷爷", "爺爺", "奶奶", "外公", "外婆", "姥姥", "姥爷", "叔叔", "阿姨", "舅舅", "姑姑", "姨妈", "姨媽", "岳父", "岳母", "公公", "婆婆", "姐夫", "嫂子",
        "儿子", "兒子", "女儿", "女兒", "孩子", "老师", "老師", "同伴", "搭档", "搭檔", "合租的", "房东", "房東", "发小", "發小", "老友", "同桌", "队友", "隊友",
    ].sorted { $0.count > $1.count }
    /// 一个「人」：小 / 老 / 阿 + 姓；亲友称呼（前面可带 我 / 我的）；我 / 我的 + 单字亲属（我妈、我哥）；大 / 二 / 三 / 表 / 堂 + 哥姐弟妹；他 / 她 / 他们 / 她们 / 别人 / 人家。
    private static var zhPersonPattern: String {
        let rel = zhRelations.map { NSRegularExpression.escapedPattern(for: $0) }.joined(separator: "|")
        return "(?:(?:我的|我)?(?:\(rel))|(?:我的|我)[爸妈媽哥姐弟妹]|[大二三四表堂亲親][哥姐弟妹]|[小老阿][\(commonSurnames)]|他们|她们|他們|她們|他|她|别人|別人|人家)"
    }
    /// 人前面这些字 = 那个人是被垫的 / 一起垫的（帮小王垫、给小王垫、我和同事垫、对 / 向 / 为 …），不算他垫。
    private static let zhNotPayerBefore: Set<Character> = ["帮", "幫", "替", "给", "給", "和", "跟", "与", "與", "同", "对", "對", "向", "为", "為", "其", "另", "把", "被"]

    private static func isChinesePaidForYou(_ text: String) -> Bool {
        let ns = text as NSString
        func matches(_ pattern: String) -> [NSTextCheckingResult] {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
            return regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        }
        func char(before range: NSRange) -> Character? {
            range.location > 0 ? ns.substring(with: NSRange(location: range.location - 1, length: 1)).first : nil
        }
        // ① 帮 / 替 / 给 + 我 / 我们 / 咱们 + (先…)? + 垫：句首没写是谁时后面得有「了 / 过 / 的」（「帮我垫一下」是求人）；前面是 请 / 烦 / 你 / 您 也是求人。
        let me = "(?:我们|我們|咱们|咱們|咱|我)"
        for m in matches("(?:帮|替|给|幫|給)\(me)\(zhFrontAdverbs){0,2}\(zhFrontVerb)") {
            if let before = char(before: m.range) {
                if !"请請烦煩你您".contains(before) { return true }
            } else {
                let rest = ns.substring(from: m.range.location + m.range.length)
                if let first = rest.first, "了过過的".contains(first) { return true }
            }
        }
        // ② 「付」只跟在 帮 / 替 + 我（们）后面（「给我付了工资」是进账）；前面得有别的字当主语，不是求人的开口。
        for m in matches("(?:帮|替|幫)\(me)\(zhFrontAdverbs){0,2}付") {
            if let before = char(before: m.range), !"请請烦煩你您".contains(before) { return true }
        }
        // ③ 人 + (副词 ≤ 2)? + 垫；这个人是不是付钱的，要看他前面同一小句里有没有 帮 / 替 / 给（`zhPersonIsFronted`）。
        for m in matches("\(zhPersonPattern)\(zhFrontAdverbs){0,2}\(zhFrontVerb)") {
            if let before = char(before: m.range), zhNotPayerBefore.contains(before) { continue }
            var clauseStart = 0
            var i = m.range.location
            while i > 0 {
                let c = ns.substring(with: NSRange(location: i - 1, length: 1))
                if c.unicodeScalars.contains(where: { zhClauseBreaks.contains($0) }) { clauseStart = i; break }
                i -= 1
            }
            let pre = ns.substring(with: NSRange(location: clauseStart, length: m.range.location - clauseStart))
            if zhPersonIsFronted(pre: pre) { continue }
            return true
        }
        return false
    }

    /// 小句的分界（顿号不算：「帮小王、小李垫了」是一句）。
    private static let zhClauseBreaks = CharacterSet(charactersIn: ",，.。;；:：!！?？\n…")
    /// 人和 帮 / 替 / 给 之间夹着这些动作 ⇒ 帮的是前面那个人，垫的是后面这个人（给孩子报班我老公垫了 500）。
    private static let zhActionChars: Set<Character> = Set("买買订訂点點叫交打充寄取拿带帶办辦报報租付刷请請做")

    /// `pre` = 这个人前面、同一小句里的字。true = 他是被垫的 / 一起垫的，不拒绝。
    private static func zhPersonIsFronted(pre: String) -> Bool {
        // 「我和 / 我跟 / 我与 / 我同 + 几个字 + 人」= 一起垫。
        if pre.range(of: "我(?:和|跟|与|與|同)[^我]{0,4}$", options: .regularExpression) != nil { return true }
        let me = "(?:我们|我們|咱们|咱們|咱|我)"
        guard let regex = try? NSRegularExpression(pattern: "(?<![付转轉借还還送寄卖賣租交分发發])[帮幫替给給]") else { return false }
        let ns = pre as NSString
        let hits = regex.matches(in: pre, range: NSRange(location: 0, length: ns.length))
        for m in hits.reversed() {
            let after = ns.substring(from: m.range.location + m.range.length)
            // 「帮我（先）垫」不算：那是别人替我垫（①）。
            if after.range(of: "^\(me)\(zhFrontAdverbs){0,2}\(zhFrontVerb)", options: .regularExpression) != nil { continue }
            var between = Array(after)
            // 合租的「租」不是动作。
            var k = 1
            while k < between.count { if between[k] == "租", between[k - 1] == "合" { between[k] = "合" }; k += 1 }
            if between.last == "的" { return true }
            return !between.contains(where: { zhActionChars.contains($0) })
        }
        return false
    }

    // MARK: ①' 别人替你付 · 英文

    private static let enOwnerWords: Set<String> = ["i", "i've", "i'd", "i'm", "i'll", "we", "we've", "we're", "we'd", "we'll", "me", "myself", "ourselves"]
    /// 主语前面的小词（just / already …），读主语时先剥掉。
    private static let enFillers: Set<String> = ["just", "already", "also", "even", "kindly", "then", "now", "really", "actually", "all", "has", "have", "had", "'ve", "'d", "later", "earlier"]
    /// 这些词当主语 ⇒ 不是人（时间、饭、交通、常见店名、动词）。
    private static let enNotPeople: Set<String> = [
        "just", "already", "yesterday", "today", "tonight", "tomorrow", "lunch", "dinner", "breakfast", "brunch", "coffee", "tea", "drinks", "drink",
        "uber", "taxi", "cab", "train", "bus", "ticket", "tickets", "bill", "bills", "groceries", "shopping", "food", "pizza", "curry", "burger", "snacks",
        "rent", "tesco", "starbucks", "amazon", "sainsbury's", "lidl", "aldi", "costa", "pret", "netflix", "spotify", "paid", "got", "covered", "fronted",
        "cash", "card", "so", "and", "but", "also", "this", "that", "it", "there", "here", "who", "which", "what", "how", "when", "if", "later", "earlier",
        "the", "a", "an", "my", "our", "your", "his", "her", "their", "for", "to", "on", "of",
    ]
    /// 宾语是 my / our 时，这些词当主语是机构 / 平台 / 付款方（Client paid 500 for my design work），不是替你付的人。
    private static let enNotPersonForMyOur: Set<String> = [
        "client", "customer", "buyer", "tenant", "lodger", "employer", "company", "work", "office", "school", "uni", "university",
        "insurance", "council", "bank", "vinted", "ebay", "depop", "etsy", "airbnb",
    ]
    private static let enPronounPayers: Set<String> = ["he", "she", "they", "someone", "somebody", "anyone", "somebody's"]

    private static func isEnglishPaidForYou(_ text: String) -> Bool {
        guard let verbRegex = try? NSRegularExpression(pattern: #"(?i)\b(?:fronted|paid|covered|got|picked\s+up)\b"#),
              let sentenceBreak = try? NSRegularExpression(pattern: #"[,;:!?\n]|\.(?=\s|$)"#) else { return false }
        let ns = text as NSString
        for m in verbRegex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let verb = ns.substring(with: m.range).lowercased()
            // 动词后面这一小句（到逗号 / 句号为止）。
            let afterAll = ns.substring(from: m.range.location + m.range.length)
            let afterRange = NSRange(location: 0, length: (afterAll as NSString).length)
            let cut = sentenceBreak.firstMatch(in: afterAll, range: afterRange)?.range.location ?? (afterAll as NSString).length
            let clause = (afterAll as NSString).substring(to: cut)
            // 宾语：for me / for us / for my … / for our …（动词和 for 之间最多 40 个字符），covered / fronted 另有「covered me / us / my …」。
            var object: String?
            if let r = clause.range(of: #"(?i)^[^,;:!?\n]{0,40}?\bfor\s+(me|us|my|our)\b"#, options: .regularExpression) {
                let tail = clause[r].split(whereSeparator: { $0 == " " }).last.map(String.init)?.lowercased() ?? ""
                object = tail
            }
            if object == nil, verb == "covered" || verb == "fronted", let r = clause.range(of: #"(?i)^\s+(me|us|my|our)\b"#, options: .regularExpression) {
                object = clause[r].trimmingCharacters(in: .whitespaces).lowercased()
            }
            guard let object else { continue }
            // 「paid me / paid us (back) …」= 别人给我钱（Tom paid me 30 for my bike），不是替我付。
            if verb == "paid", clause.range(of: #"(?i)^\s+(?:me|us)\b"#, options: .regularExpression) != nil { continue }
            // 动词前面的一截（上一个句读之后）。
            let before = ns.substring(to: m.range.location)
            let beforeRange = NSRange(location: 0, length: (before as NSString).length)
            var start = 0
            for b in sentenceBreak.matches(in: before, range: beforeRange) { start = b.range.location + b.range.length }
            let segment = (before as NSString).substring(from: start)
            var tokens = segment.split(whereSeparator: { $0.isWhitespace }).map(String.init)
            guard !tokens.isEmpty else { continue }
            if tokens.contains(where: { enOwnerWords.contains($0.lowercased().replacingOccurrences(of: "’", with: "'").trimmingCharacters(in: CharacterSet(charactersIn: ".!"))) }) { continue }
            while let last = tokens.last, enFillers.contains(last.lowercased()) { tokens.removeLast() }
            guard var subject = tokens.last else { continue }
            for suffix in ["'s", "’s", "'", "’"] where subject.hasSuffix(suffix) { subject = String(subject.dropLast(suffix.count)); break }
            let lower = subject.lowercased()
            guard !lower.isEmpty, !enNotPeople.contains(lower), lower.first?.isLetter == true else { continue }
            if object == "me" { return true }
            if enNotPersonForMyOur.contains(lower) { continue }
            // us / my / our：he / she / they / someone、亲友称呼、或词表外的大写名字。
            if enPronounPayers.contains(lower) || relationWordsLatin.contains(lower) || ["mum", "mom", "dad", "mother", "father", "parents", "boss", "gran", "nan", "grandma", "grandpa"].contains(lower) { return true }
            if subject.first?.isUppercase == true { return true }
        }
        return false
    }

    // MARK: ② 「垫」读人

    /// 说到这些词 ⇒ 是替公司垫的，不读人（中文子串，英文整词）。
    static let companyWordsCJK = ["公司", "单位", "老板", "领导", "财务", "报销"]
    static let companyWordsLatin = ["work", "office", "company", "boss", "expenses", "expense", "expensed", "claim", "claims", "claiming"]
    /// 不当名字的指代（中文 X 读到它们 ⇒ 不读；英文 for 后面读到它们同理）。
    static let notNames: Set<String> = ["我", "他", "她", "它", "你", "咱", "忙", "个忙", "我们", "他们", "她们", "它们", "你们", "咱们", "大家",
                                        "me", "him", "her", "them", "us", "you", "it", "himself", "herself", "themselves", "myself"]
    /// 英文小写也认的亲友称呼（其余得首字母大写才当名字，免得「fronted 50 for lunch」读出 lunch）。
    static let relationWordsLatin: Set<String> = [
        "friend", "brother", "sister", "mum", "mom", "dad", "colleague", "coworker", "co-worker", "roommate", "flatmate", "cousin",
        "uncle", "aunt", "husband", "wife", "partner", "girlfriend", "boyfriend", "neighbour", "neighbor", "mate", "buddy", "son", "daughter",
    ]

    /// 「帮 / 替 X 垫（付）」的 X；读不出（或属于公司那一类）⇒ nil。纯函数，只看句子，⛔ 不判档位（调用方先判草稿档位是报销）。
    static func frontedForName(_ utterance: String) -> String? {
        let text = utterance.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !mentionsCompany(text) else { return nil }
        let name = chineseFrontedFor(text) ?? englishFrontedFor(text)
        guard let name, !name.isEmpty, name.count <= 20, !notNames.contains(name.lowercased()) else { return nil }
        return name
    }

    static func mentionsCompany(_ text: String) -> Bool {
        if companyWordsCJK.contains(where: { text.contains($0) }) { return true }
        let lowered = text.lowercased()
        return companyWordsLatin.contains { word in
            lowered.range(of: "(?<![\\p{L}])" + NSRegularExpression.escapedPattern(for: word) + "(?![\\p{L}])", options: .regularExpression) != nil
        }
    }

    /// 中文：「帮 / 替 / 给」（含「帮忙给 / 帮忙替」和繁体「幫 / 幫忙給 / 給」）+ X + 「垫付 / 垫」（「帮 / 替」后面也认「付」；「给」不认：付给 / 转给 / 借给 / 还给 的「给」前面有动词，不算）。
    /// X 从「帮 / 替 / 给」后面第一个字读起，**碰到动作字 / 时间词 / 吃喝车票房费这类词就停**（第 1 个字不判）：「替同事买咖啡垫了 30」读 同事，不读「同事买咖啡」；
    /// 「的」后面接亲友称呼才接着读（「女朋友的妈妈」「帮小王的午饭垫了」读 小王）；停完 Han 字超过 4 个（带「的」「和」的放宽到 8 个）、
    /// 或是大家 / 部门 / 团队 / 我们组这类一群人 ⇒ 读不出。（RULINGS 202，2026-12-16 补，戊）
    /// 返回 X 和「垫付 / 垫 / 付」那个动词在句子里的位置（`readingText` 要动那一小段）。
    private static func chineseFrontedForMatch(_ text: String) -> (name: String, verb: NSRange)? {
        let pattern = #"帮忙给|帮忙替|幫忙給|幫忙替|帮|替|幫|(?<![付转轉借还還送寄卖賣租交分发發])[给給]"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = text as NSString
        for m in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let prefix = ns.substring(with: m.range)
            let allowsPay = !(prefix.hasSuffix("给") || prefix.hasSuffix("給")) || prefix.hasPrefix("帮忙") || prefix.hasPrefix("幫忙")
            if let hit = frontedSegment(in: ns, from: m.range.location + m.range.length, allowsPay: allowsPay) {
                if let name = frontedName(from: hit.segment) { return (name, hit.verb) }
            }
        }
        return nil
    }

    /// 从 `start` 往后找第一个动词（垫付 / 墊付 / 垫 / 墊 / 付），中间不能有数字和标点、最多 16 个字符；返回中间那一段和动词的位置。
    private static func frontedSegment(in ns: NSString, from start: Int, allowsPay: Bool) -> (segment: String, verb: NSRange)? {
        let blocked = CharacterSet(charactersIn: ",，.。;；:：!！?？、\"“”'‘’「」（）()").union(.decimalDigits)
        var i = start
        while i < ns.length, i - start <= 16 {
            let c = ns.substring(with: NSRange(location: i, length: 1))
            if c.unicodeScalars.contains(where: { blocked.contains($0) }) { return nil }
            let two = i + 2 <= ns.length ? ns.substring(with: NSRange(location: i, length: 2)) : ""
            let prev = i > start ? ns.substring(with: NSRange(location: i - 1, length: 1)) : ""
            if ["垫付", "墊付"].contains(two) {
                return (ns.substring(with: NSRange(location: start, length: i - start)), NSRange(location: i, length: 2))
            }
            if c == "垫" || c == "墊" {
                let next = i + 1 < ns.length ? ns.substring(with: NSRange(location: i + 1, length: 1)) : ""
                let notAVerb = (!next.isEmpty && zhNotFrontedNext.contains(next)) || ["床", "椅", "鞋", "沙发", "沙發"].contains(prev)
                if !notAVerb { return (ns.substring(with: NSRange(location: start, length: i - start)), NSRange(location: i, length: 1)) }
            }
            if c == "付", allowsPay, !["小", "老", "阿"].contains(prev) {
                return (ns.substring(with: NSRange(location: start, length: i - start)), NSRange(location: i, length: 1))
            }
            i += 1
        }
        return nil
    }

    /// 读到动词之前的那一段里的名字（规则见 `chineseFrontedForMatch`）。
    private static let zhNameStopWords = [
        "昨天", "今天", "前天", "昨晚", "今晚", "今早", "刚才", "剛才", "刚刚", "剛剛", "早上", "早晨", "中午", "下午", "晚上", "上午", "上周", "上週", "上个月", "上個月",
        "这周", "這週", "本周", "周末", "週末", "星期", "上次", "已经", "已經", "午饭", "午餐", "晚饭", "晚餐", "早饭", "早餐", "夜宵", "宵夜", "水电", "水電", "房租",
        "外卖", "外賣", "咖啡", "奶茶", "火锅", "火鍋", "打车", "打車",
    ]
    private static let zhNameStopChars: Set<Character> = Set(
        "买買订訂点點叫交打充还還寄取拿带帶修办辦报報租在去到从從用刷把给給吃喝饭餐票费費车車房酒茶菜单單账賬先都全又就也再")
    private static let zhCollectives = ["大家", "大伙", "大夥", "全家", "全班", "全组", "全組", "全体", "全體", "部门", "部門", "团队", "團隊", "小组", "小組", "我们", "我們", "咱们", "咱們", "你们", "你們", "他们", "他們", "她们", "她們", "它们", "它們"]
    private static let zhCollectiveSuffixes: [Character] = ["组", "組", "部", "队", "隊", "团", "團", "班", "科", "室", "处", "處"]

    /// 「…的 + 人」里「的」后面那个人：亲友称呼、称呼 + 小 / 老 + 姓、小 / 老 + 姓。
    private static func isNamedPersonTail(_ tail: String) -> Bool {
        if zhRelations.contains(tail) { return true }
        let rel = zhRelations.map { NSRegularExpression.escapedPattern(for: $0) }.joined(separator: "|")
        return tail.range(of: "^(?:(?:\(rel))?[小老阿][\(commonSurnames)])$", options: .regularExpression) != nil
    }

    private static func frontedName(from rawSegment: String) -> String? {
        let chars = Array(rawSegment.trimmingCharacters(in: .whitespaces))
        guard !chars.isEmpty else { return nil }
        // 整段是「…的 + 人」（合租的小刘、隔壁的小陈、修车的老王、新来的同事）⇒ 整段当名字，不在「的」或动作字前面断。
        if let de = chars.lastIndex(of: "的"), de >= 1, de <= 4, isNamedPersonTail(String(chars[(de + 1)...])) {
            let head = String(chars[..<de])
            if !zhNameStopWords.contains(where: { head.hasPrefix($0) }), !head.contains("的"), head != "我" {
                return finishName(String(chars))
            }
        }
        var i = 0
        while i < chars.count {
            if i >= 1 {
                let rest = String(chars[i...])
                let isHeZu = chars[i] == "租" && chars[i - 1] == "合"   // 合租的「租」不是动作
                if zhNameStopWords.contains(where: { rest.hasPrefix($0) }) || (zhNameStopChars.contains(chars[i]) && !isHeZu) { break }
                if chars[i] == "的" {
                    // 开头的「我的」不是名字的一部分（我的好朋友）。
                    if i == 1, chars[0] == "我" { i += 1; continue }
                    // 「的」后面接亲友称呼才接着读（女朋友的妈妈），别的（小王的午饭）在「的」前面停。
                    let after = String(chars[(i + 1)...])
                    if let rel = zhRelations.first(where: { after.hasPrefix($0) }) { i += 1 + rel.count; continue }
                    if let first = after.first, "爸妈媽哥姐弟妹".contains(first) { i += 2; continue }
                    break
                }
            }
            i += 1
        }
        return finishName(String(chars[..<i]))
    }

    private static func finishName(_ raw: String) -> String? {
        let name = raw.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty, !name.hasPrefix("忙"), !name.hasPrefix("助"), !notNames.contains(name.lowercased()) else { return nil }
        if zhCollectives.contains(where: { name.contains($0) }) { return nil }
        if let last = name.last, zhCollectiveSuffixes.contains(last), name.count > 1 { return nil }
        // 字数：开头的「我 / 我的」不计；带称呼的放宽到 6 个，带「的 / 和」的放宽到 8 个。
        var counted = name
        for lead in ["我的", "我"] where counted.hasPrefix(lead) && counted.count > lead.count { counted = String(counted.dropFirst(lead.count)); break }
        let hanCount = counted.unicodeScalars.filter { $0.properties.isIdeographic }.count
        let relaxed = name.contains("的") || name.contains("和") || name.contains("跟") || name.contains("与") || name.contains("與") || name.contains("及")
        let hasRelation = zhRelations.contains(where: { counted.contains($0) })
        return hanCount <= (relaxed ? 8 : (hasRelation ? 6 : 4)) ? name : nil
    }

    private static func chineseFrontedFor(_ text: String) -> String? { chineseFrontedForMatch(text)?.name }

    /// 交给 1.0 规则读金额之前的那一份句子（只影响读数；原话照存：草稿的商户是 `readingFrontedFor` 拿原话读的）。
    /// 1.0 见到「人名 + 付了 N」会把那个数收起来，所以「替 / 帮 X 垫付了 120」读不出金额（请补充金额 / 多少钱？）；
    /// 读出了「替谁垫」的中文句子 ⇒ 把那一处「垫付 / 墊付 / 墊」当「垫」看，繁体的「幫 / 給」顺手折成简体（1.0 的垫付词表只认简体）。
    /// 只动「帮 / 替 X」到动词那一小段；没读出 X（「小王垫付了 120」「公司垫付了 120」）、X 是公司那一类、说的是「付」没说「垫」（「帮朋友付了 40 的饭」）⇒ 原样返回。
    static func readingText(_ utterance: String) -> String {
        let text = utterance.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !mentionsCompany(text), let hit = chineseFrontedForMatch(text) else { return utterance }
        let ns = text as NSString
        guard ["垫付", "墊付", "垫", "墊"].contains(ns.substring(with: hit.verb)) else { return utterance }
        let head = ns.substring(to: hit.verb.location)
            .replacingOccurrences(of: "幫", with: "帮").replacingOccurrences(of: "給", with: "给")
        return head + "垫" + ns.substring(from: hit.verb.location + hit.verb.length)
    }

    /// 英文："fronted [amount] for <Name>"（名字首字母大写，或亲友称呼；「for my friend Sam」读 Sam）。
    private static func englishFrontedFor(_ text: String) -> String? {
        let pattern = #"(?i)\bfronted\s+(?:[£$€¥]?\s*\d[\d.,]*\s*[a-z]{0,8}\s+)?(?:(?!for\b)[\p{L}'’-]+\s+){0,3}?for\s+((?:(?:my|our|a|an|the|his|her|their)\s+)?[\p{L}][\p{L}'’-]*(?:\s+[\p{L}][\p{L}'’-]*)?)"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let m = regex.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)),
              m.numberOfRanges > 1 else { return nil }
        var words = (text as NSString).substring(with: m.range(at: 1)).split(separator: " ").map(String.init)
        if let first = words.first, ["my", "our", "a", "an", "the", "his", "her", "their"].contains(first.lowercased()) { words.removeFirst() }
        guard let head = words.first else { return nil }
        func clean(_ w: String) -> String {
            var s = w
            for suffix in ["'s", "’s", "'", "’"] where s.hasSuffix(suffix) { s = String(s.dropLast(suffix.count)) }
            return s
        }
        func capitalized(_ w: String) -> Bool { w.first.map { $0.isUppercase } ?? false }
        let headClean = clean(head)
        if relationWordsLatin.contains(headClean.lowercased()) {
            // 「for my friend Sam」：称呼后面紧跟一个大写名字就读那个名字；否则读称呼本身。
            if words.count > 1, capitalized(words[1]) { return clean(words[1]) }
            return headClean
        }
        return capitalized(headClean) ? headClean : nil
    }

    /// 草稿档位是报销、而且读出了 X ⇒ 改成借给 X 的欠条：档位 = 借出、商户 = X、清掉分类和共享标（借还的人名不是一家店）。
    /// 其余一个字不动（金额、日期、备注、税务标照旧）。照「借给张三 500」那条现成的路落。
    static func readingFrontedFor(_ draft: LedgerSentenceDraft, utterance: String) -> LedgerSentenceDraft {
        guard draft.kind == .reimbursable, let who = frontedForName(utterance) else { return draft }
        var out = draft
        out.kind = .loan
        out.merchant = who
        out.category = nil
        out.categoryWasUserSelected = false
        out.categoryEvidence = .noEvidence
        out.shared = false
        return out
    }
}
