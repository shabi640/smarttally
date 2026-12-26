//
//  KeeperRules.swift
//  finance · v7 掌柜（P1-E7）
//
//  掌柜的 **v7 代码侧判据**（纯函数，零模型、零 SwiftData）。1.0 的路由（`AssistantRouterRules`）认不得 v7 的词：
//  「电力」「额度」「工资 3200」「问小王借了 500」「这个贴税」「洗衣机保两年」…… 在 1.0 规则层里不是域外就是追问
//  （2026-11-09 用 swiftc 直接编 1.0 规则源码跑探针实测：「工资 3200」「电力还剩多少」「不要电力了」「这个贴税」
//  「洗衣机保两年」「额度改成 150」「星巴克这个月」都落 outOfScope；「问小王借了 500」「小王还了我 200」落 unclear；
//  「这个月电力 1200」落 log）。所以 `KeeperEngine` 先过这一层，没命中再交给 1.0 的路由。
//
//  ⚠️ 这一层只做「这句话在说哪件 v7 的事、带的数是几」，⛔ 不写库、不读库、不出文案（文案在 `KeeperCopy`）。
//     库里的名字（店名、模板名、欠条名单）由调用方读好了传进来。
//  ⚠️ 金额一律走 1.0 的 `LedgerSentenceRules.amountCandidates`（千分位 / k / 万 / 中文数词都在那儿，全 App 唯一一份）。
//

import Foundation

enum KeeperRules {

    // MARK: - 店名（库里读出来传进来）

    /// 一家店的几种叫法。
    struct ShopName: Hashable, Sendable {
        /// 库里的名字（默认店 = 英文规范名，用户开的店 = 用户写的）。
        var canonical: String
        /// 中文显示名（默认店「咖啡」；用户开的店 = 原名）。
        var zh: String
        /// 英文显示名（默认店 = 规范名）。
        var en: String

        /// 这家店在一句话里可能被叫成的样子（长的在前）。
        var spellings: [String] {
            var out = [zh + "铺", zh + "店", zh, canonical + " shop", canonical]
            if en != canonical { out += [en + " shop", en] }
            var seen = Set<String>()
            return out.filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
                .sorted { $0.count > $1.count }
        }
    }

    // MARK: - 数

    /// 句子里像金额的数（1.0 口径）。
    static func amounts(_ text: String) -> [Double] {
        LedgerSentenceRules.amountCandidates(in: text).map(\.value)
    }

    /// 「一句里有好几个数，这一张是多少？」那几颗贴纸能印的金额：`amounts` 去掉**小数便士**（「Fuel 152.9p every litre」的 152.9p）。
    /// W1b · WIN-034（总控 11-14 跟进二第三条）：1.0 的 `amountCandidates` 只把整数便士换算（「30p」= £0.30），带小数的照数读成 152.9；
    /// 1.0 自己的单价判据把这种说法算「低于币种精度的报价，不能当成同数英镑落卡」、不落草稿 —— 是 v7 拿候选印贴纸时把它印成了 £152.90
    /// （点了就记错数）。⛔ 1.0 的读法不动（`finance/Services/`），只在印贴纸这一处不印它。
    static func stickerAmounts(_ text: String) -> [Double] {
        let ns = text as NSString
        return LedgerSentenceRules.amountCandidateSpans(in: text).compactMap { span -> Double? in
            guard span.token.contains(".") || span.token.contains(",") else { return span.value }
            let end = span.range.location + span.range.length
            guard end < ns.length else { return span.value }
            return hit(#"^\s*p(?![\p{L}])"#, ns.substring(from: end)) ? nil : span.value
        }
    }

    /// 恰好一个金额时给它，否则 nil。
    static func singleAmount(_ text: String) -> Double? {
        let all = amounts(text)
        return all.count == 1 ? all[0] : nil
    }

    // MARK: - 问句

    /// 像不像一句问话（问号、吗、多少、几、how much…）。
    static func isQuestion(_ text: String) -> Bool {
        if text.contains("?") || text.contains("？") { return true }
        return hit(#"(?:吗|呢|多少|几张|几次|几个|什么时候|怎么样|怎样|如何|剩多少|还剩|还有多少)"#, text)
            || hit(#"\b(?:how much|how many|what|when|how's|how is|left\?|remaining\?)\b"#, text)
    }

    /// 宽一点的问句判据（第四轮 W1a 放手的闸用的那一份，W1b 挪到这里给贴纸那条规则一起用；`KeeperHandoff.isQuestion` 转调它）：
    /// 除了上面那几个，还认 什么 / 哪 / 谁 / 怎么 / 是不是 / 有没有…、教我 / 帮助，英文的 wh- 词与句首助动词。
    static let questionZH = #"[？?]|吗|呢|多少|几(?:张|次|个|笔|天|块|号|点|月|年|岁|成|家|回|样)|什么|啥|哪|谁|怎么|怎样|如何|为什么|为啥|干嘛|是不是|有没有|能不能|可不可以|要不要|会不会|对不对|是否|还剩|剩多少|还有多少|还差|多久|几时|何时|教我|教一下|帮助|使用说明|说明书|指南"#
    static let questionEN = #"\?|\b(?:how|what|when|where|which|who|whom|whose|why)\b|^\s*(?:is|are|was|were|do|does|did|can|could|should|would|will|have|has|had|shall|am)\b|\b(?:help|tutorial|explain|guide me)\b"#

    static func asksSomething(_ text: String) -> Bool {
        hit(questionZH, text, caseInsensitive: false) || hit(questionEN, text)
    }

    // MARK: - 电力（可选的总额度）

    static let powerPattern = #"(?:电力|预算|\bpower\b|\bbudget\b)"#
    /// 「电力公司 / 电费 / 账单」里那个「电」不是电力。
    static let powerFalseFriends = #"(?:公司|费|账单|\bbill\b|\bcompany\b|\bbank\b)"#

    static func mentionsPower(_ text: String) -> Bool {
        hit(powerPattern, text) && !hit(powerFalseFriends, text)
    }

    /// 「不要电力了」「电力不要了」「remove power」。
    static func powerRemoval(_ text: String) -> Bool {
        guard mentionsPower(text) else { return false }
        return hit(#"(?:不要|取消|关掉|撤掉|去掉|停掉|不用|不设|删掉|删了|撤了)(?:了)?(?:本月|这个月)?(?:的)?(?:电力|预算)"#, text)
            || hit(#"(?:电力|预算)(?:就|先|也)?(?:不要|取消|关掉|撤掉|去掉|停掉|不用|不设|删掉|删了|撤了)"#, text)
            || hit(#"\b(?:remove|cancel|turn off|drop|clear|delete|stop|get rid of|no more)\b\s+(?:the\s+|my\s+|this\s+month'?s\s+|monthly\s+)*(?:power|budget)\b"#, text)
            || hit(#"\b(?:power|budget)\s+off\b|\b(?:no|without)\s+(?:power|budget)\b"#, text)
    }

    /// 「电力还剩多少」「power left?」。
    static func powerQuery(_ text: String) -> Bool {
        guard mentionsPower(text), amounts(text).isEmpty, !powerRemoval(text) else { return false }
        return isQuestion(text) || hit(#"(?:剩|还有|情况|状态)|\b(?:left|remaining|status)\b"#, text)
    }

    /// 「这个月电力 1200」「power 1200 this month」「电力改成 1500」→ 1200。问句 / 撤电力 / 带别的金额都不算。
    static func powerSet(_ text: String) -> Double? {
        guard mentionsPower(text), !powerRemoval(text), let amount = singleAmount(text), amount > 0 else { return nil }
        // 「电力剩 200 了吗」是问；「电力还剩 200」是陈述现状，也不是设。
        if isQuestion(text) || hit(#"(?:剩|还有)|\b(?:left|remaining)\b"#, text) { return nil }
        return amount
    }

    // MARK: 第四轮 W1b：电力那三条在什么时候不该认（审查清单 A1「电力句里有店名就当额度，有购买动词就不收」）
    //
    // 改前：句子里只要有「电力 / 预算 / power / budget」+ 一个数就当设整月电力 ——「咖啡预算 100」「Coffee budget 100」
    // 「power cable 9.99」「预算内买了双鞋 300」「budget airline ticket 89」「超预算了 50」都摆成「设本月电力」的确认小票。

    /// 「预算 / budget」前面点了一家店（「咖啡预算 100」「Food budget 300」「不要咖啡预算了」「coffee budget left?」）：
    /// 说的是这家店的额度 —— 返回店的规范名，引擎按额度办（设 / 撤 / 问）。⚠️ 只认「预算 / budget」：「电力 / power」本来就是整月的叫法。
    static func powerWordNamesShop(_ text: String, shops: [ShopName]) -> String? {
        guard hit(#"预算|\bbudget\b"#, text), !powerIsNotTheSubject(text) else { return nil }
        return mentionedShop(text, shops: shops)
    }

    /// 「电力 / 预算」在这句里不是被设 / 撤 / 问的那件事：
    /// · 后面紧跟一个名词（"power cable" "power bank" "budget airline" "budget hotel"）—— 那是东西的名字；
    /// · 句里有买东西 / 付钱的动词（「预算内买了双鞋 300」「bought a power cable」）—— 那是一笔开销；
    /// · 「预算内 / 预算外 / 超预算 / over budget」—— 说的是花得怎么样，不是在定电力。
    static func powerIsNotTheSubject(_ text: String) -> Bool {
        if hit(#"\b(?:power|budget)\s+(?!(?:to|at|is|was|of|for|this|that|left|remaining|status|off|limit|please|plan|amount|setting|setup|cap)\b)[a-z]{2,}"#, text) { return true }
        if hit(purchaseVerbs, text) { return true }
        return hit(#"(?:预算|电力)\s*(?:之)?(?:内|外|以内|以外)|超(?:出|过)?(?:了)?\s*(?:预算|电力)|(?:预算|电力)\s*超(?:了|支|出)?|超支|\b(?:over|under|within|on)\s+budget\b"#, text)
    }

    /// 买东西 / 付钱的动词（中英）。
    static let purchaseVerbs = #"买了|买|购|入手|下单|付了|花了|刷了|订了|充了|交了|\b(?:bought|buy|buying|purchased?|ordered|paid|spent)\b"#

    /// 剪掉「预算内 / 预算外 / 超预算 / within budget」这种说花得怎么样的闲话（W1b：「预算内买了双鞋 300」交给 1.0 之前剪掉 ——
    /// 1.0 见了「预算」会把金额收起来、反问多少钱）。没有就原样。
    static func budgetRemarkStripped(_ text: String) -> String {
        let out = replacing(#"(?:在)?(?:预算|电力)\s*(?:之)?(?:内|外|以内|以外)|超(?:出|过)?(?:了)?\s*(?:预算|电力)|\b(?:within|under|over|on)\s+budget\b"#,
                            in: text, with: " ")
        return out == text ? text : collapse(out)
    }

    // MARK: - 按店额度

    static let limitPattern = #"(?:额度|限额|\blimit\b)"#

    static func mentionsLimit(_ text: String) -> Bool { hit(limitPattern, text) }

    /// 「这家店额度不要了」「取消咖啡的额度」「remove the limit」。
    static func limitRemoval(_ text: String) -> Bool {
        guard mentionsLimit(text) else { return false }
        return hit(#"(?:不要|取消|去掉|撤掉|删掉|不定|不设)(?:了)?\S{0,8}?(?:额度|限额)"#, text)
            || hit(#"(?:额度|限额)(?:就|先|也)?(?:不要|取消|去掉|撤掉|删掉|不定|不设)"#, text)
            || hit(#"\b(?:remove|cancel|drop|clear|delete|no)\b\s+(?:the\s+|this\s+|that\s+|my\s+)?(?:\w+\s+)?limit\b"#, text)
    }

    /// 「额度改成 £150」「咖啡额度 120」「set limit to 150」→ 金额。
    static func limitSet(_ text: String) -> Double? {
        guard mentionsLimit(text), !limitRemoval(text), let amount = singleAmount(text), amount > 0 else { return nil }
        if isQuestion(text) || hit(#"(?:剩|还有)|\b(?:left|remaining)\b"#, text) { return nil }
        return amount
    }

    /// 「额度还剩多少」类的问句（交给问账那一支，带上店名）。
    static func limitQuery(_ text: String) -> Bool {
        mentionsLimit(text) && amounts(text).isEmpty && !limitRemoval(text) && isQuestion(text)
    }

    /// 「这家店」「this shop」：额度 / 问账里指上一句说到的那家店。
    static func refersToThisShop(_ text: String) -> Bool {
        hit(#"(?:这家|这个店|这家店|这铺|那家)|\b(?:this|that) (?:shop|place|one)\b"#, text)
    }

    // MARK: - 进账

    /// 进账的来源（「工资 3200」「利息 4.2」「妈妈转了 200」「卖了旧相机 80」）。nil = 不是进账的说法。
    /// 第四轮 W1b（清单 A1「进账要有给我 / 到账的形式」）：钱是往外走的（`moneyGoesOut`）⇒ nil ——「给妈妈转了 200」「发红包 200」
    /// 「给阿姨发工资 3000」「信用卡利息 23.5」「用工资卡付了 200」「payday drinks 45」改前都被记成进账。
    /// 没照清单字面改成「必须有给我 / 到账」：那样「工资 3200」「利息 4.2」「妈妈转了 200」这些现在记对了的进账（单测钉着）会一起丢掉。
    static func incomeSource(_ text: String) -> IncomeSource? {
        guard let source = incomeWordSource(text), !moneyGoesOut(text) else { return nil }
        return source
    }

    /// 钱往外走的几种说法（W1b）：这些句子里的「转 / 工资 / 红包 / 利息 / payday」不是进账。
    /// · 「给 + 别人 + 转 / 打 / 汇 / 发 / 包 / 付 / 买…」（「给妈妈转了」「给阿姨发工资」「给我妈转了」；「给我转了」「老板给我发了奖金」是进账，不算）；
    /// · 「转 / 打 / 汇 + 数 + 给别人」（「转了 300 给弟弟」）；
    /// · 「发 / 包 / 塞 / 随 / 派 + 红包」（「发红包」「包了个红包」；「收红包」「抢了个红包」是进账）；
    /// · 「用 / 刷 / 拿 + …卡」「工资卡付了」（拿哪张卡付的钱）；
    /// · 「信用卡 / 贷款 / 房贷 / 花呗… 的利息、罚息、滞纳金」（付出去的利息）；
    /// · 英文：工资 / 奖金 / 利息只是修饰后面的词（"payday drinks" "salary sacrifice" "interest charge"）、"credit card interest" "late fee"。
    static func moneyGoesOut(_ text: String) -> Bool {
        let notMe = #"(?!我(?![妈爸哥姐弟妹老儿女家媳婆公朋同])|俺|咱)"#
        if hit(#"给"# + notMe + #"[^\s\d£$€¥，,。]{0,8}?(?:转|打|汇|发|包|塞|付|买|充|寄|交)"#, text) { return true }
        if hit(#"(?:转|打|汇)(?:账|款)?(?:了|过)?\s*[£$€¥]?\s*\d[\d,.]*\s*(?:块钱|块|元|镑)?\s*(?:钱)?\s*给"# + notMe, text) { return true }
        if hit(#"(?:发|包|塞|随|派|送)(?:了)?\s*(?:个|一个|个大|俩)?\s*红包"#, text) { return true }
        if hit(#"(?:用|刷|拿)\s*[^\s\d£$€¥，,。]{0,6}?卡|(?:工资卡|储蓄卡|信用卡|银行卡|借记卡)\s*(?:付|刷|买|消费|花|支付)"#, text) { return true }
        if hit(#"(?:信用卡|贷款|房贷|车贷|网贷|花呗|白条|借呗|透支|分期|逾期)\s*(?:的)?\s*(?:利息|手续费|罚息|滞纳金|年费)|罚息|滞纳金"#, text) { return true }
        if hit(#"\b(?:pay ?day|salary|bonus|pay ?check|pay ?cheque|interest)\s+(?!(?:came|comes|arrived|arrives|landed|lands|went|is|was|of|from|in|today|this|for|payment|paid|deposited|deposit|day|me|just|finally)\b)[a-z]{3,}"#, text) { return true }
        return hit(#"\b(?:credit card|card|loan|mortgage|overdraft|car loan)\s+interest\b|\binterest\s+(?:charge|charged|fee|on)\b|\blate fee\b"#, text)
    }

    /// 进账的那几个词各指哪一种来源（不看钱往哪走）。
    static func incomeWordSource(_ text: String) -> IncomeSource? {
        if hit(#"(?:工资|薪水|薪资|发薪|月薪)|\b(?:salary|wages?|pay ?check|pay ?day|got paid|pay came in)\b"#, text) {
            return .salary
        }
        if hit(#"利息|\binterest\b"#, text) { return .interest }
        if hit(#"(?:卖了|卖掉|卖出|二手卖)|\bsold\b"#, text) { return .sale }
        if hit(#"(?:转给我|转了我|给我转|打给我|转我|转账给我|转来)|\b(?:transferred me|sent me|transfer from|e-?transfer)\b"#, text)
            // 「妈妈转了 200」：句首是别人（⛔ 不是「我转了小王 200」）、紧跟着就是钱。
            || hit(#"^\s*(?!我)[^\s\d£$€¥]{1,6}?转(?:了|来)\s*[£$€¥]?\s*\d"#, text) {
            return .transfer
        }
        if hit(#"(?:进账|收入|奖金|红包|压岁钱)|\b(?:income|bonus)\b"#, text) { return .otherIncome }
        return nil
    }

    /// 进账是谁给的（「妈妈转了 200」→ 妈妈；「200 from Mum」→ Mum）。读不出 = nil（工资由调用方补「公司」）。
    /// W1b（W1a-NOTES §9）：句首的「今天 / 昨天 / 刚才…」不是付款人（「昨天妈妈转了我 300」改前付款人读成「昨天妈妈」）。
    static func incomePayer(_ text: String) -> String? {
        let body = replacing(#"^\s*(?:今天|今早|今晚|昨天|昨晚|前天|刚才|刚刚|早上|上午|中午|下午|晚上)\s*"#, in: text, with: "")
        if let m = captures(#"^\s*([^\s\d£$€¥]{1,6}?)\s*(?:转给我|转了我|给我转了?|打给我|转我|转来|转账给我|转了)"#, body)?.first {
            return cleanName(m)
        }
        if let m = captures(#"\bfrom\s+([A-Z][\p{L}'’\-]+(?:\s+[A-Z][\p{L}'’\-]+)?)"#, text, caseInsensitive: false)?.first {
            return cleanName(m)
        }
        if let m = captures(#"^\s*([A-Z][\p{L}'’\-]+)\s+(?:sent|transferred)\s+me\b"#, text, caseInsensitive: false)?.first {
            return cleanName(m)
        }
        return nil
    }

    // MARK: - 借还

    /// 「问小王借了 500」「borrowed 500 from Wang」「Wang lent me 500」→ 借入（我欠别人）。返回对方的名字（可能读不出 = ""）。
    /// 第四轮 W1b（清单 A1「借入不收我 / me」）：对方读出来是「我 / me」的不算借入 ——「小李跟我借了 200」「Tom borrowed 50 from me」
    /// 改前记成「问我借了」「问 me 借了」的借入（方向反了）；它们是别人问我借，归 `lentTo`（借出）。
    static func borrowedFrom(_ text: String) -> String? {
        if let m = captures(#"(?:问|找|向|跟|管)\s*([^\s\d£$€¥借]{1,6}?)\s*借(?:了|来|到|过)?"#, text)?.first {
            return borrowedCounterparty(m)
        }
        if let m = captures(#"^\s*([^\s\d£$€¥]{1,6}?)\s*借(?:给|了)我(?![\p{Han}])"#, text)?.first {
            return borrowedCounterparty(m)
        }
        if let m = captures(#"我欠\s*([^\s\d£$€¥]{1,6}?)\s*(?:[£$€¥]|\d)"#, text)?.first {
            return borrowedCounterparty(m)
        }
        if hit(#"\bborrowed\b"#, text) {
            guard let who = captures(#"\bfrom\s+([\p{L}'’\-]+)"#, text)?.first else { return "" }
            return borrowedCounterparty(who)
        }
        if let m = captures(#"^\s*([\p{L}'’\-]+)\s+(?:lent|loaned)\s+me\b"#, text)?.first { return borrowedCounterparty(m) }
        if let m = captures(#"\bi owe\s+([\p{L}'’\-]+)"#, text)?.first { return borrowedCounterparty(m) }
        return nil
    }

    /// 「小李跟我借了 200」「小王问我借了 500 块」「Tom borrowed 50 from me」→ 借出（别人问我借、对方欠我）。返回借钱的那个人（读不出 = ""）。
    /// W1b：`borrowedFrom` 不再收「我 / me」之后，这几句交给它（方向照句子：句首那个人问我借的）。⛔ 只认对方在句首、「我 / me」是出借的一方这一种形状。
    static func lentTo(_ text: String) -> String? {
        if let m = captures(#"^\s*([^\s\d£$€¥，,。]{1,6}?)\s*(?:问|找|向|跟|管)\s*我\s*借(?:了|走|去|过)?"#, text)?.first {
            return named(m) ?? ""
        }
        if let m = captures(#"^\s*([\p{L}'’\-]+)\s+borrowed\b(?:\s+[£$€]?\d[\d,.]*)?\s+from\s+me\b"#, text)?.first {
            return named(m) ?? ""
        }
        return nil
    }

    /// 「小李还了我 200」「收到小李还的 200」「Li paid me back 200」→ 别人还我。返回对方名字（读不出 = ""）。
    /// W1b：「他 / 她 / they」这类代词不是名字 ⇒ ""（钱庄里那一侧只有一个人就是他，否则问一句「谁还的？」；对方第 48 句「他还了我 200」改前读成一个叫「他」的人）。
    static func gotBackFrom(_ text: String) -> String? {
        if let m = captures(#"^\s*([^\s\d£$€¥]{1,6}?)\s*(?:把钱)?还(?:了|给)?我"#, text)?.first { return named(m) ?? "" }
        if let m = captures(#"收到\s*([^\s\d£$€¥]{1,6}?)\s*还的"#, text)?.first { return named(m) ?? "" }
        if let m = captures(#"^\s*([\p{L}'’\-]+)\s+(?:paid|gave)\s+me\s+back\b"#, text)?.first { return named(m) ?? "" }
        if let m = captures(#"^\s*([\p{L}'’\-]+)\s+repaid\s+me\b"#, text)?.first { return named(m) ?? "" }
        if let m = captures(gotBackFromPattern, text)?.first { return named(m) ?? "" }
        return nil
    }

    /// 「got 20 back from Amazon / Tom」：英文这一种形状里，from 后面可能是人（还钱）也可能是商户（退款）—— 引擎拿账上的名字分（W1b · 清单 A1）。
    static let gotBackFromPattern = #"\bgot\b.*\bback\s+from\s+([\p{L}'’\-]+)"#

    /// 「还了 200」「还给小王 200」「还了小王 200」「paid Wang back 200」→ 我还别人。返回对方名字（读不出 = ""）。
    static func repaidTo(_ text: String) -> String? {
        if hit(#"^\s*(?:我)?(?:已经)?还(?:了|给|清)"#, text) || hit(#"^\s*还\s*[£$€¥]?\s*\d"#, text) {
            let name = captures(#"还(?:了|给)?\s*([^\s\d£$€¥了给]{1,6}?)\s*(?:[£$€¥]|\d)"#, text)?.first
            return name.flatMap(named) ?? ""
        }
        if let m = captures(#"\b(?:paid|repaid|gave)\s+([\p{L}'’\-]+)\s+back\b"#, text)?.first {
            let name = cleanName(m)
            return name?.lowercased() == "me" ? nil : (name ?? "")
        }
        if let m = captures(#"\b(?:paid back|repaid)\s+([\p{L}'’\-]+)"#, text)?.first {
            let name = cleanName(m)
            return name?.lowercased() == "me" ? nil : (name ?? "")
        }
        return nil
    }

    // MARK: - AA

    /// 说了 AA / 平分 / split 吗（1.0 的 `splitPolarity` 对裸「AA」跟在拉丁店名后面时读不出 —— 「Nando's 96 AA」探针实测 shared=false）。
    /// 第四轮 W1b（W1a-NOTES §9 · 对方第 46 / 47 句）：「AA」后面紧跟一个英文词（"AA membership" "AA batteries"）是名字 / 品名；
    /// "banana split" "split peas" 是吃的 —— 都不是分摊（改前问「几个人分？」）。别的「AA」「split」照旧；
    /// 「AA」后面跟的是 with / between / among / by / it / this / that / evenly / equally / together 这几个虚词（"AA with Tom 30"）照旧算分摊。
    /// 商户兜底（`merchantFallback`）剪「AA」「split」用同一个判据（`splitWordsAsNoise`），名字里的「AA」「split」不剪。
    static func mentionsAA(_ text: String) -> Bool {
        if hit(aaAsSplit + #"|AA制|aa制|平分|均摊|分摊|一起付"#, text, caseInsensitive: false) { return true }
        let sansFood = replacing(#"\bbanana\s+splits?\b|\bsplit\s+peas?\b"#, in: text, with: " ")
        return hit(#"\b(?:split|go halves|going halves|halves|share the bill)\b"#, sansFood)
    }

    /// 当「分摊」讲的「AA」：前后不贴英文字母，后面也不紧跟一个英文词（虚词除外，见 `mentionsAA`）。
    static let aaAsSplit = #"(?<![A-Za-z])AA(?![A-Za-z])(?!\s*(?!(?i:with|between|among|by|it|this|that|evenly|equally|together)\b)[A-Za-z]{2,})"#

    /// 商户兜底里当噪音剪掉的分摊词：与 `mentionsAA` 同一个判据（"AA membership" "banana split" 是名字 / 吃的，留着）。
    /// 「AA制」排在最前（改前「AA」先剪、留下一个「制」，「AA制 吃饭 120」的商户读成「制 吃饭」）。
    static let splitWordsAsNoise = #"AA制|"# + aaAsSplit + #"|平分|均摊|分摊|(?<!banana\s)\bsplit\b(?!\s+peas?\b)|\bhalves\b"#

    /// 几个人分（含我）：「四个人 AA」「4 人」「split four ways」「4 of us」「go halves」= 2。读不出 = nil。
    static func peopleCount(_ text: String) -> Int? {
        if let m = captures(peopleCountZH, text)?.first,
           let n = smallNumber(m), (2...20).contains(n) {
            return n
        }
        if let m = captures(#"\b([0-9]{1,2}|two|three|four|five|six|seven|eight|nine|ten)\s+(?:people|persons|ways|of us)\b"#, text)?.first,
           let n = smallNumber(m), (2...20).contains(n) {
            return n
        }
        if let m = captures(#"\b(?:between|among)\s+([0-9]{1,2}|two|three|four|five|six|seven|eight|nine|ten)\b"#, text)?.first,
           let n = smallNumber(m), (2...20).contains(n) {
            return n
        }
        if hit(#"\b(?:go|going)\s+halves\b|\bhalves\b"#, text) { return 2 }
        return nil
    }

    /// 中文的人数（「四个人」「4 人」「两位」）。W1b：前面贴着数字的不算（「200 人民币」改前被切出「00 人」，商户读成「火锅 民币」），「人民币」不算。
    static let peopleCountZH = #"(?<![0-9.])([0-9]{1,2}|[一二两三四五六七八九十]{1,2})\s*(?:个)?(?:人(?!民币)|位)"#

    /// 剪掉「四个人」「split four ways」这类人数说法（它们里面的数不是钱，免得被读成第二个金额）。
    static func strippingPeopleCount(_ text: String) -> String {
        var out = text
        for p in [peopleCountZH,
                  #"\bsplit\s+([0-9]{1,2}|two|three|four|five|six|seven|eight|nine|ten)\s+ways\b"#,
                  #"\b([0-9]{1,2}|two|three|four|five|six|seven|eight|nine|ten)\s+(?:people|persons|ways|of us)\b"#,
                  #"\b(?:between|among)\s+([0-9]{1,2}|two|three|four|five|six|seven|eight|nine|ten)\b"#] {
            out = replacing(p, in: out, with: " ")
        }
        return collapse(out)
    }

    // MARK: - 贴纸

    /// 一句话里说到的贴纸（记一笔时顺手贴）：「报税」→ 税、「线上」→ 线上、「报销」→ 报销、「退款」→ 退款、「保两年」→ 保。
    static func stickers(in text: String) -> Set<Sticker> {
        var out: Set<Sticker> = []
        if hit(#"报税|贴税|抵税|\btax\b|\btax[- ]deductible\b"#, text) { out.insert(.tax) }
        if hit(#"线上|网上|网购|\bonline\b"#, text) { out.insert(.online) }
        if hit(#"报销|垫付|\b(?:claim|expense it|reimburs\w*)\b"#, text) { out.insert(.claim) }
        if hit(#"退款|退货|退了|\brefund(?:ed)?\b"#, text) { out.insert(.refund) }
        if warrantyYears(text) != nil { out.insert(.warranty) }
        if mentionsAA(text) { out.insert(.aa) }
        return out
    }

    /// 「这个贴税」「刚才那笔报销」「mark that as tax」：给**已有**的那张小票贴贴纸（没有金额）。返回要贴的那张。
    /// 第四轮 W1b（清单 A1「贴纸要有这张 / 这笔 / that one，而且不是问句」）：问句不算（「这个月线上花了多少」「Did that refund come through?」
    /// 「这个月报税的小票有哪些」改前都被当成给刚才那张贴纸）；「这个月 / this month」这类时段里的「这个 / this」不算指着一张。
    /// 没照清单字面去掉「这个 / this / it」：「这个贴税」「mark it as tax」现在办对了（单测钉着），时段词剪掉之后它们照旧算。
    static func stickerCommand(_ text: String) -> Sticker? {
        guard amounts(text).isEmpty, !asksSomething(text), pointsAtOneForSticker(text) else { return nil }
        return stickerWord(text)
    }

    /// 问一张小票的贴纸（「Did that refund come through?」「刚才那张算报销吗」）：指着一张、说了贴纸的词、又是问句 ——
    /// 规则答不了（W1b：没联网时回「要联网」，⛔ 不再当成给它贴纸）。
    static func asksAboutSticker(_ text: String) -> Bool {
        amounts(text).isEmpty && asksSomething(text) && pointsAtOneForSticker(text) && stickerWord(text) != nil
    }

    /// 指着一张（剪掉「这个月 / this month」这类时段之后再看）。
    private static func pointsAtOneForSticker(_ text: String) -> Bool {
        let rest = replacing(#"(?:这个|那个|这|那|上个|下个)\s*(?:月|星期|礼拜|周|季度|年|期)|\b(?:this|that|last|next)\s+(?:month|week|year|period|time|morning|afternoon|evening|weekend|quarter)\b"#,
                             in: text, with: " ")
        return hit(#"(?:这个|这张|这笔|那张|那笔|刚才|刚刚|上一张|最后一张)"#, rest)
            || hit(#"\b(?:this|that|this one|that one|the last one|last receipt|last one|it)\b"#, rest)
    }

    private static func stickerWord(_ text: String) -> Sticker? {
        if hit(#"贴税|报税|标税|算税|\btax\b"#, text) { return .tax }
        if hit(#"(?:贴|标|加)?保修|贴保|\bwarranty\b"#, text) { return .warranty }
        if hit(#"线上|网上|\bonline\b"#, text) { return .online }
        if hit(#"报销|\bclaim\b|\bexpense\b"#, text) { return .claim }
        if hit(#"退款|\brefund\b"#, text) { return .refund }
        if hit(#"(?<![A-Za-z])AA(?![A-Za-z])|\bsplit\b"#, text, caseInsensitive: false) { return .aa }
        return nil
    }

    // MARK: - 保修

    /// 「洗衣机保两年」「保修 3 年」「2 year warranty」→ 年数（1…10）。
    static func warrantyYears(_ text: String) -> Int? {
        if let m = captures(#"保(?:修)?\s*([0-9]{1,2}|[一二两三四五六七八九十])\s*年"#, text)?.first,
           let n = smallNumber(m), (1...10).contains(n) { return n }
        if let m = captures(#"\b([0-9]{1,2}|one|two|three|four|five|six|seven|eight|nine|ten)[- ]years?\s+(?:warranty|guarantee)\b"#, text)?.first,
           let n = smallNumber(m), (1...10).contains(n) { return n }
        if let m = captures(#"\b(?:warranty|guarantee|guaranteed)\s+(?:for\s+)?([0-9]{1,2}|one|two|three|four|five|six|seven|eight|nine|ten)\s+years?\b"#, text)?.first,
           let n = smallNumber(m), (1...10).contains(n) { return n }
        return nil
    }

    /// 「洗衣机保两年」→ 洗衣机（保修说的是哪件东西）。
    static func warrantySubject(_ text: String) -> String? {
        if let m = captures(#"^\s*(?:给|把)?\s*([^\s\d£$€¥]{1,10}?)\s*(?:的)?\s*保(?:修)?\s*(?:[0-9]{1,2}|[一二两三四五六七八九十])\s*年"#, text)?.first {
            return cleanName(m)
        }
        if let m = captures(#"^\s*(?:the\s+|my\s+)?([\p{L}'’\- ]{2,24}?)\s+(?:has\s+)?(?:a\s+)?(?:[0-9]{1,2}|one|two|three|four|five)[- ]years?\s+(?:warranty|guarantee)"#, text)?.first {
            return cleanName(m)
        }
        if let m = captures(#"^\s*(?:the\s+|my\s+)?([\p{L}'’\- ]{2,24}?)\s+(?:is\s+)?(?:under\s+)?(?:warranty|guarantee|guaranteed)\b"#, text)?.first {
            return cleanName(m)
        }
        return nil
    }

    // MARK: - 规则（商家 → 店）

    /// 「以后星巴克都记到咖啡」「always put Pret in Coffee」→ (商家, 店的规范名)。店必须是库里认得的。
    static func ruleCommand(_ text: String, shops: [ShopName]) -> (merchant: String, shop: String)? {
        let patterns: [(String, Bool)] = [
            (#"以后\s*[「“"]?(.+?)[」”"]?\s*(?:都|全|全部)?(?:记到|记在|记进|归到|归|算到|算作|算|放到|放进|进)\s*[「“"]?(.+?)[」”"]?(?:吧|了)?\s*$"#, true),
            (#"^\s*[「“"]?(.+?)[」”"]?\s*以后(?:都|全|全部)?(?:记到|记在|记进|归到|归|算到|算作|算|放到|放进|进)\s*[「“"]?(.+?)[」”"]?(?:吧|了)?\s*$"#, true),
            (#"^\s*(?:from now on|always)\s*,?\s*(?:put|file|log|count)\s+(.+?)\s+(?:in|into|under|as|to)\s+(.+?)\s*\.?$"#, false),
            (#"^\s*(.+?)\s+(?:always\s+)?(?:goes|go|belongs)\s+(?:in|into|to|under)\s+(.+?)(?:\s+from now on)?\s*\.?$"#, false),
        ]
        for (pattern, _) in patterns {
            guard let groups = captures(pattern, text), groups.count == 2 else { continue }
            guard let merchant = cleanName(groups[0]), let shop = mentionedShop(groups[1], shops: shops) else { continue }
            // 商家本身就是一家店的名字（「以后咖啡都算吃饭」）不是规则。
            if mentionedShop(merchant, shops: shops) != nil, merchant.count <= 4 { continue }
            return (merchant, shop)
        }
        return nil
    }

    // MARK: - 店名

    /// 句子里点名的店（最长的叫法赢），返回规范名。拉丁字母的名字按整词认（「Fun」不吃「funny」）。
    static func mentionedShop(_ text: String, shops: [ShopName]) -> String? {
        var best: (name: String, length: Int)?
        let lowered = text.lowercased()
        for shop in shops {
            for spelling in shop.spellings {
                let s = spelling.lowercased()
                guard !s.isEmpty, lowered.contains(s) else { continue }
                if s.unicodeScalars.allSatisfy({ $0.isASCII }) {
                    guard LedgerSentenceRules.occursAsWord(spelling, in: text, boundary: .latinLetters) else { continue }
                }
                if best == nil || s.count > best!.length { best = (shop.canonical, s.count) }
            }
        }
        return best?.name
    }

    /// 「改成日用」「换到吃饭铺」「move to Food」：改去哪家店（落点那一侧的店名）。
    static func targetShop(_ text: String, shops: [ShopName]) -> String? {
        guard let m = captures(#"(?:改成|改到|换成|换到|挪到|归到|记到|算到|放到|移到|搬到|\bto\b|\binto\b|\bunder\b)\s*(.+)$"#, text)?.first else {
            return nil
        }
        return mentionedShop(m, shops: shops)
    }

    // MARK: - 商户兜底（模型没给商户时，从原话里切）

    /// 「星巴克 32」→ 星巴克；「Nando's 96 四个人 AA」→ Nando's；「在 Pret 花了 5.2」→ Pret。
    /// 只切**用户自己打的字**（剪掉金额、币种、贴纸词、人数、日子之后剩下的那一小段）；剩下的太长 / 像一句话就不要。
    /// ⚠️ 只在模型那一格空着时用（生产里模型读商户；单测与模型挂了时靠它）。草稿上 SHOP 一格印「掌柜填的」，用户看得见、改得掉。
    /// W1b：「got 20 back from Amazon」那种退款，商户是 from 后面那个词；日子那一截（「上周三」「3 days ago」「the day before yesterday」）
    /// 先按 1.0 `dayPrior` 剪掉（改前「上周三星巴克 32」的商户是「上周三星巴克」、「coffee 3.5 the day before yesterday」是「coffee the day before」）。
    static func merchantFallback(_ text: String) -> String? {
        if let m = captures(#"(?:^|\s)(?:在|去|at|in|from)\s*([^\s\d£$€¥，,。]{1,16})\s*(?:花了|买了|吃了|喝了|付了|消费|spent|paid|for)"#, text)?.first {
            return cleanName(m)
        }
        if let m = captures(#"\bback\s+from\s+([\p{L}'’&\-]+)"#, text)?.first { return cleanName(m) }
        var rest = strippingPeopleCount(LedgerSentenceRules.dayPrior(text).remainder)
        for token in LedgerSentenceRules.amountCandidates(in: rest).map(\.token) {
            rest = rest.replacingOccurrences(of: token, with: " ")
        }
        let noise = [
            #"[£$€¥￥]"#, #"\b(?:GBP|USD|EUR|JPY|CNY|pounds?|quid|bucks|dollars?|euros?|yen)\b"#,
            #"(?:人民币|港币|港元|英镑|镑|块钱|块|元|日元|円|美元|欧元)|\b(?:RMB|HKD)\b"#,
            splitWordsAsNoise,
            #"(?:公司|单位)?报销|报公司|公司付|报税|贴税|抵税|退款|退货|线上|网上|\btax\b|\bclaim\b|\brefund\b|\bonline\b"#,
            #"保(?:修)?\s*(?:[0-9]{1,2}|[一二两三四五六七八九十])\s*年|\b(?:[0-9]{1,2}|one|two|three|four|five)[- ]years?\s+warranty\b"#,
            #"今天|昨天|前天|刚才|刚刚|早上|中午|晚上|下午|\b(?:today|yesterday|just now|this morning|tonight)\b"#,
            #"(?:花了|买了|付了|记一笔|记一下|记)|\b(?:spent|paid|bought|log)\b"#,
        ]
        for p in noise { rest = replacing(p, in: rest, with: " ") }
        let trimmed = collapse(rest).trimmingCharacters(in: CharacterSet(charactersIn: " ，,。.!！?？:：-—·"))
        guard !trimmed.isEmpty, trimmed.count <= 24 else { return nil }
        let words = trimmed.split(separator: " ")
        guard words.count <= 4, trimmed.contains(where: { $0.isLetter }) else { return nil }
        // 一整句话（带动词 / 代词 / 指代 / 问句）不是店名。
        if hit(#"(?:我|你|他|她|们|的时候|因为|所以|这个|那个|这笔|那笔|这张|那张|多少|怎么|吗|呢)|\b(?:i|we|you|my|the bill|because|this|that|how|what)\b"#, trimmed) { return nil }
        return trimmed
    }

    // MARK: - 问账的追问

    /// 「上个月呢」「and last month?」：只换一个时段、别的照上一问。
    static func isPeriodOnlyFollowUp(_ text: String) -> Bool {
        let stripped = replacing(#"(?:那|那么|呢|吗|的|呀|啊|？|\?|！|!|。|\.|,|，)|\b(?:and|what about|how about|then)\b"#,
                                 in: text, with: " ")
        let core = collapse(stripped)
        guard !core.isEmpty, core.count <= 14 else { return false }
        guard LedgerQueryRules.periodPrior(core) != nil || LedgerQueryRules.periodPrior(text) != nil else { return false }
        // 剩下的全是时段词（「上个月」「last month」）：剪掉时段词后不剩实词。
        let leftover = replacing(#"(?:上上个月|上个月|这个月|本月|上月|今天|昨天|这周|本周|上周|今年|去年|全部|所有)|\b(?:last|this|month|week|year|today|yesterday|all|time)\b"#,
                                 in: core, with: "")
        return collapse(leftover).isEmpty
    }

    /// 「只看星巴克」「only Starbucks」→ 星巴克。
    static func onlyMerchantFollowUp(_ text: String) -> String? {
        if let m = captures(#"^\s*(?:只看|只要|就看|光看)\s*(.+?)\s*(?:的)?\s*(?:吧|呢)?\s*$"#, text)?.first { return cleanName(m) }
        if let m = captures(#"^\s*(?:only|just)\s+(.+?)\s*\??\s*$"#, text)?.first { return cleanName(m) }
        return nil
    }

    /// 句子里有时段词吗（「这个月」「last week」）。
    static func mentionsPeriod(_ text: String) -> Bool {
        LedgerQueryRules.mentionsPeriodWord(text) || LedgerQueryRules.periodPrior(text) != nil
    }

    // MARK: - 设置

    /// 「换成法语」「switch the language to French」：v7 只有中英、跟系统。
    static func mentionsLanguageSwitch(_ text: String) -> Bool {
        let lang = hit(#"(?:语言|中文|英文|英语|法语|德语|西班牙语|葡萄牙语|日语|韩语)|\b(?:language|french|german|spanish|portuguese|japanese|korean|chinese|english)\b"#, text)
        let verb = hit(#"(?:换|切|改|设|调|用)|\b(?:switch|change|set|use|in)\b"#, text)
        return lang && verb && amounts(text).isEmpty
    }

    /// 1.0 有、v7 砍掉的设置（App 锁、模块开关、金额模糊、≈ 记号、概念卡、回顾评语、计次……）：一句拒绝，⛔ 不让
    /// `CapabilityShim.apply` 的 `.notInV7` 冒到 UI（简报补充 1）。键名 = `CapabilityKey.rawValue`。
    static let cutCapabilities: Set<String> = [
        "appLanguageSet", "appLockEnable", "appLockDisable", "appLockGrace",
        "moduleEnable", "moduleDisable", "rowDensitySet",
        "amountBlurEnable", "amountBlurDisable", "approxSymbolEnable", "approxSymbolDisable",
        "widgetBarsSet", "walletReceiptEnable", "walletReceiptDisable",
        "reviewRemarkEnable", "reviewRemarkDisable", "reviewSeenReset",
        "shortcutLinkReset", "diagnosticsClear", "conceptCardEnable", "conceptCardDisable",
        "featureGuide", "capabilityIndex", "navigateTo",
        "tallyCountedSet", "tallyCountedAdd", "tallyCountedRemove",
    ]

    /// v7 里有、但不在掌柜条上办的设置：一句指路（去哪一页）。键名 → 去处。
    enum Elsewhere: String, Sendable {
        case vault, billingDay, homeCurrency, shops, rules, bills, export, restore, history, settings
    }

    static func elsewhere(forCapability key: String) -> Elsewhere? {
        switch key {
        case "savingsGoalSet", "savingsGoalClear": return .vault
        case "monthPeriodSet": return .billingDay
        case "homeCurrencySet": return .homeCurrency
        case "categoryCreate", "categoryRename", "categoryDelete": return .shops
        case "ruleDelete", "ruleUpsertWithHistory": return .rules
        case "recurringAdd", "recurringUpdate", "recurringSetActive", "recurringConfirmDue", "recurringDelete",
             "recurringSkipDue", "recurringConfirmDueWithAmount": return .bills
        case "exportLedger", "exportTaxYear": return .export
        case "importLedger": return .restore       // 文110：导入有自己的去处（设置 · 从备份恢复），不再指去导出
        case "assistantLogRead", "assistantUndoLast": return .history
        case "settingsRead": return .settings
        default: return nil
        }
    }

    /// 一句话命中的几条能力一起指向哪个去处（`KeeperEngine.configureReply` 里「候选全在同一处办」那一步）。`text` = 用户那句原话
    /// （和 `AssistantCapabilityMatcher.options` 匹配候选时同一份）。
    /// 全都归同一处 ⇒ 那一处；**导入和导出一起命中**（且只有这两条）⇒ 看句子本身：
    /// · 句里说了「导出」或英文单词 export ⇒ 说的是导出，`.export`（中文导入那一族收着「把备份.*导」，「把备份导出来」「把备份导出一份发给自己」
    ///   也会连带命中导入）；
    /// · 没说 ⇒ 当导入、`.restore`（英文「import a backup」「restore my backup」逐字含着导出那一族的宽词 `backup`，
    ///   `AssistantCapabilityMatcher.table` 里写明「导入必须排在导出之前」就是为了不把导入答成导出）。
    /// 导入单开去处（文110）之前这两条同属 `.export`，一句话不用等模型就指去导出；分开之后不补这一条，就会掉去等模型挑（没模型时落「设置在齿轮里」）。
    /// 别的混合（比如设存钱目标 + 改币种）⇒ nil，照旧交模型挑。
    static func elsewhere(forCandidates keys: [String], text: String) -> Elsewhere? {
        guard let first = keys.first, let place = elsewhere(forCapability: first) else { return nil }
        if keys.allSatisfy({ elsewhere(forCapability: $0) == place }) { return place }
        if keys.contains("importLedger"), keys.allSatisfy({ $0 == "importLedger" || $0 == "exportLedger" }) {
            return saysExport(text) ? .export : .restore
        }
        return nil
    }

    /// 英文「delete / remove + the / my / that + 店名 + one / receipt / entry」（「Delete the coffee one」「Remove that Corner Café receipt」，文137）。
    /// 店名 1–3 个词；不带金额；「the last one」「that one」这类指刚才那张的不算（名字位是 last / latest / previous 等）。
    /// 反例照旧不认：「Delete the coffee shop」（结尾不是 one / receipt / entry）、「Delete my coffee limit」。
    static func deletesNamedEntry(_ text: String) -> Bool {
        guard amounts(text).isEmpty, !isQuestion(text) else { return false }
        let name = #"[\p{L}\p{N}'’&.\-]+(?:\s+[\p{L}\p{N}'’&.\-]+){0,2}"#
        let pattern = #"^\s*(?:please\s+)?(?:delete|remove)\s+(?:the|my|that)\s+("# + name + #")\s+(?:one|receipt|entry)\s*(?:please)?\s*[.!]?\s*$"#
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let r = Range(m.range(at: 1), in: text) else { return false }
        let skipped: Set<String> = ["last", "latest", "previous", "recent", "first", "newest", "same", "other", "whole", "entire", "wrong", "old", "new", "current", "this"]
        return !skipped.contains(text[r].lowercased().trimmingCharacters(in: .whitespaces))
    }

    /// 句子里说了「导出」或英文单词 export（不分大小写，按词：`exports`、`exporter` 不算）。
    static func saysExport(_ text: String) -> Bool {
        text.contains("导出") || text.range(of: #"\bexport\b"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// 没联网时「还原备份」「把备份还原一下」「怎么恢复备份」「怎么导入备份」这类说法（题 450 A，2026-12-15 起）：都回恢复页那一句
    /// （`KeeperCopy.elsewhere(.restore)`，文110，不新写字）。在掌柜自己这一层认（⛔ 不改 1.0 的 `AssistantRouter`：它的设置类动词里没有「还原」，
    /// 这些话原来被判 `.unclear` 反问「记一笔，还是问一下？」、问「怎么恢复备份」回的是记账的教法）。
    /// 句子里要同时有「备份 / backup」和一个恢复动词（还原 / 恢复 / 导入 / 载入 / 读回，restore / import / recover / load）；
    /// 带金额的不算（记账句）、说了「导出」/ export 的不算（那是导出）。⚠️ 不碰「恢复」「还原」单独出现的话（「还原这一笔」「恢复默认」）。
    static func asksToRestoreBackup(_ text: String) -> Bool {
        guard amounts(text).isEmpty, !saysExport(text) else { return false }
        let zh = #"(?:还原|恢复|导入|载入|读回|找回)\s*(?:一下)?\s*(?:我的|这个|那个|这份|那份|一份|一个|旧的|旧)?\s*(?:的)?\s*(?:账本)?\s*备份"#
        let zhBa = #"把\s*(?:我的|这份|那份|旧的|旧)?\s*(?:账本)?\s*备份\s*(?:给)?\s*(?:还原|恢复|导进|导入|载入|读进|读回|找回)"#
        let zhHow = #"备份\s*(?:怎么|怎样|如何)\s*(?:还原|恢复|导入|导进)"#
        if hit(zh, text) || hit(zhBa, text) || hit(zhHow, text) { return true }
        let en = #"\b(?:restore|restoring|import|importing|recover|recovering|reload|load)\b[^.?!,;]{0,30}\bbackups?\b"#
        let enAfter = #"\bbackups?\b[^.?!,;]{0,12}\b(?:restore|import)\b"#
        return hit(en, text) || hit(enAfter, text)
    }

    // MARK: - AI 接口批 F5：掌柜补的提案（规格 §9 第 5 步）
    //
    // 撤销、收摊、改日期 / 备注 / 换店：都是规则认、两个大脑都有（RULINGS B「规则就能认的两边都有」）。
    // ⚠️ 这里只认「这句话在说哪件事」，⛔ 不读库：撤哪一条、收哪一天、改哪一张由引擎去库里找。
    // 日子只认 1.0 `LedgerSentenceRules.dayPrior` 读得出的那几种（今天 / 昨天 / 前天 / N 天前 / 周几），⛔ 不另写一套日期算术。

    /// 「撤销」「撤回刚才那次」「把刚才那笔撤销」「undo」「undo that」：撤最近一条能撤的回执。
    /// 问句（「撤销在哪」「能撤销吗」）、带金额的、说一批的不算；「取消」不收（草稿卡挂着时「算了 / 取消」是不要这张草稿）。
    static func undoCommand(_ text: String) -> Bool {
        guard amounts(text).isEmpty, !isQuestion(text), !EntryEditRules.mentionsBatch(text) else { return false }
        let tail = #"\s*(?:吧|了|一下)?\s*[。！!.]?\s*$"#
        let what = #"(?:刚才|刚刚|上一步|上一次|上一笔|最后一步|(?:刚才|刚刚|最后)?那(?:一)?(?:笔|次|步|下|条))"#
        if hit(#"^\s*(?:请|帮我|你)?\s*(?:撤销|撤回|撤掉)\s*(?:一下)?\s*"# + what + "?" + tail, text) { return true }
        if hit(#"^\s*(?:请|帮我)?\s*(?:把)?\s*"# + what + #"\s*(?:撤销|撤回|撤掉)"# + tail, text) { return true }
        return hit(#"^\s*(?:please\s+)?(?:undo|take back)(?:\s+(?:that|it|the last one|the last change|my last change|what you just did))?\s*(?:please)?\s*[.!]?\s*$"#, text)
    }

    /// 「收摊」「帮我收摊」「今天收摊吧」→ 0（今天，或由引擎按时段改成昨天，见 `closeDayNamesDay`）；「把昨天的补收了」「补收昨天」「昨天的摊收了」→ 1；前天 → 2。
    /// 「close up」「close up for today」「close today」「close yesterday」同理。问句（「收摊了吗」）、提醒（「收摊提醒开着吗」）不算。
    static func closeDayCommand(_ text: String) -> Int? {
        guard amounts(text).isEmpty, !isQuestion(text),
              !hit(#"提醒|通知|几点|时间|\bremind\w*|\bnotif\w*|\balert\w*|\btime\b"#, text) else { return nil }
        let zh = hit(#"收摊|收档|补收"#, text)
        let en = hit(#"\bclose\s+(?:up|today|yesterday|the day)\b"#, text)
        guard zh || en else { return nil }
        if hit(#"前天|\bthe day before yesterday\b"#, text) { return 2 }
        if hit(#"昨天|补收|\byesterday\b"#, text) { return 1 }
        return 0
    }

    /// 「收摊」那句话有没有点名日子（今天 / 昨天 / 前天）。没点名（「收摊」「帮我收摊」）→ 引擎按时段定（F1-3）：
    /// 22:00–24:00 收今天；0:00–22:00 昨天还没收就先摆补收昨天，昨天收过了才收今天。点名「今天」就照说的收今天。
    static func closeDayNamesDay(_ text: String) -> Bool {
        hit(#"今天|今日|今晚|昨天|前天|补收|\btoday\b|\btonight\b|\byesterday\b"#, text)
    }

    /// 这句话指的是**一张**已有的小票：1.0 的单数指示语（`EntryEditRules.pointsAtOneEntry`，同一份判据）加 v7 常说的几种
    /// （「这张」「那张」「上一张」「the last one」）。说一批的（「所有」「这些」）一律不算。
    static func pointsAtOneReceipt(_ text: String) -> Bool {
        guard !EntryEditRules.mentionsBatch(text) else { return false }
        if EntryEditRules.pointsAtOneEntry(text) { return true }
        return hit(#"这张|那张|上一张|最后一张|刚才|刚刚"#, text)
            || hit(#"\b(?:the last one|that one|this one|the last receipt|that receipt|this receipt)\b"#, text)
    }

    /// 「刚才那笔是昨天的」「把这张改到前天」「that one was yesterday」「move the last one to yesterday」→ 哪一天（1.0 `dayPrior`）。
    /// 要指着一张、要说出日子、不带金额（「刚才那笔改成 30」是改金额，归 1.0 的单笔那一层）。
    static func dateEdit(_ text: String) -> LedgerSentenceDay? {
        guard !isQuestion(text), pointsAtOneReceipt(text) else { return nil }
        let prior = LedgerSentenceRules.dayPrior(text)
        guard prior.said, amounts(prior.remainder).isEmpty else { return nil }
        let verb = hit(#"改到|改成|改为|挪到|移到|放到|换到|算到|记到|其实是|应该是|是(?:在)?|日期|日子"#, text)
            || hit(#"\b(?:was|is|move|change|date|put|should be|happened)\b"#, text)
        return verb ? prior.day : nil
    }

    /// 「刚才那笔备注写上 给妈妈的」「这张备注改成 生日蛋糕」「刚才那笔的备注清掉」「note on that one: cake」「clear the note on that one」
    /// → 新备注（空串 = 清空）。要指着一张。备注最长 80 字（同 `propose_receipt_edit`），长了不认。
    static func noteEdit(_ text: String) -> String? {
        guard pointsAtOneReceipt(text) else { return nil }
        if hit(#"备注\s*(?:清掉|删掉|去掉|清空|不要了)|(?:清掉|删掉|去掉|清空)\s*(?:它的|那个|这个)?\s*备注|\b(?:clear|remove|delete)\s+(?:the\s+)?note\b"#, text) {
            return ""
        }
        let patterns = [
            #"备注\s*(?:写上|写成|改成|改为|换成|加上|记上|写|是|：|:)\s*(.+?)\s*$"#,
            #"\b(?:note|memo)(?:\s+(?:on|for|to)\s+(?:that|this|it|the last one|that one|this one))?\s*(?::|as|to|says?|saying|=)\s*(.+?)\s*$"#,
            #"\badd\s+(?:a\s+)?note(?:\s+(?:to|on)\s+(?:that|this|it|the last one|that one|this one))?\s*(?::|saying|that says)?\s*(.+?)\s*$"#,
        ]
        for p in patterns {
            guard let m = captures(p, text)?.first else { continue }
            let note = m.trimmingCharacters(in: CharacterSet(charactersIn: " 　「」“”\"'。.!！"))
            guard !note.isEmpty, note.count <= 80 else { return nil }
            return note
        }
        return nil
    }

    /// 「刚才那笔换到吃饭」「把这张挪到咖啡铺」「move that one to Food」→ 店的规范名。要指着一张、不带金额。
    static func shopEdit(_ text: String, shops: [ShopName]) -> String? {
        guard amounts(text).isEmpty, !isQuestion(text), pointsAtOneReceipt(text) else { return nil }
        guard hit(#"换到|换成|挪到|移到|改到|改成|归到|放到|搬到|算到|记到|\bmove\b|\bput\b|\bfile\b|\bchange\b"#, text) else { return nil }
        return targetShop(text, shops: shops)
    }

    // MARK: - AI 接口批 F5：摆卡（规格 §9 第 6 步；只有 `KeeperEngine.reply` 用）

    /// 「看上个月的月结单」「这个月的月结单」「打开月结单」「show last month's statement」→ 哪一期（`show_statement` 的 period 取值）。
    /// 问什么时候出、为什么的不算（那是帮助题）。没说哪一期 = 上一期（月结单是期末才出的那一张）。
    static func statementRequest(_ text: String) -> String? {
        guard hit(#"月结单|对账单|\bstatements?\b"#, text), amounts(text).isEmpty,
              !hit(#"什么时候|几号|为什么|怎么|是什么|提醒|通知|\bwhen\b|\bwhy\b|\bhow\b|\bwhat is\b|\bremind\w*|\bnotif\w*"#, text) else { return nil }
        if hit(#"这个月|本月|这期|本期|\bthis month\b|\bthis period\b|\bso far\b"#, text) { return "this_period" }
        return "last_period"
    }

    /// 「8 号那天买了什么」「昨天买了什么」「11 月 8 号花了什么」「what did I buy yesterday」「what did I spend on the 8th」→ 那一天的 dayKey。
    /// 只认问「那天都有什么」的说法；问多少钱（「昨天花了多少」）归问账那一路，⛔ 不在这里抢。
    /// W1b（清单 A2「上个月 8 号买了什么」改前摆的是本月 8 号）：日子交给 `namedDay`（认「上个月 / 这个月 / 去年」）。
    static func dayRequest(_ text: String, now: Date) -> String? {
        let asksWhat = hit(#"买了(?:什么|啥|些什么|哪些)|花了(?:什么|啥|些什么)|记了(?:什么|啥|些什么|哪些)|有(?:什么|哪些)(?:小票|账)|那天(?:的)?(?:小票|账)"#, text)
            || hit(#"\bwhat did i (?:buy|spend|get|log)\b|\breceipts? (?:on|from)\b|\bwhat (?:did i |have i )?(?:bought|logged)\b"#, text)
        guard asksWhat, !hit(#"多少|\bhow much\b|\bhow many\b"#, text) else { return nil }
        if let named = namedDay(text, now: now, rollBack: true) { return named.dayKey }
        let prior = LedgerSentenceRules.dayPrior(text)
        guard prior.said else { return nil }
        let day = calendarLastWeek(prior.day, said: text, now: now)
        return StreetClock.dayKey(LedgerSentenceRules.date(for: day, today: now, calendar: StreetClock.calendar))
    }

    // MARK: - 第四轮 W1b：1.0 读不准的日子，在 v7 这一层先读掉（清单 A1 日期那几行、A2-8、对方第 43 / 44 句）

    /// 号 / 日后面跟着这些字的不是日子（「8号线」「3 号楼」「1号店」「5号电池」「8日元」「日本」）。
    private static let notADayAfter = #"(?![码线楼房店元币式料电球位门口车桌座床机厅馆街路院台窗本语卡游券])"#
    private static let monthNames = #"january|february|march|april|may|june|july|august|september|october|november|december|jan|feb|mar|apr|jun|jul|aug|sep|sept|oct|nov|dec"#

    /// 句子里点名的那一天（「11 月 8 号」「8 号」「8日」「上个月 8 号」「on the 8th」「the 8th」「Nov 8」「8 Nov」）。
    /// 1.0 读不出这几种（`LedgerSentenceRules.refusal` 判 unsupportedDate；「8日」「the 8th」干脆当今天记）。
    /// 只给日号的落在本月（「上个月」= 上个月、「上上个月」再往前一个月）；给了月份的落在今年（「去年」= 去年）。
    /// 读出来晚于今天：`rollBack` 为 true 时只给日号的退到上个月、给了月份的退到去年（`dayRequest` 一直这样）；为 false 时 nil（记账不猜）。
    /// 「这个月 / 本月 / 今年 / this month」说明白了的晚于今天一律 nil。日子不存在（2 月 30 日）也 nil。返回 dayKey 与剪掉那一截之后的句子。
    static func namedDay(_ text: String, now: Date, rollBack: Bool) -> (dayKey: String, remainder: String)? {
        let cal = StreetClock.calendar
        let today = StreetClock.startOfDay(now)
        let year = cal.component(.year, from: now)
        let month = cal.component(.month, from: now)
        let lastYear = hit(#"去年|\blast year\b"#, text)
        let thisYear = hit(#"今年|\bthis year\b"#, text)
        // 给了月份的：「11 月 8 号」「Nov 8」「8 Nov」「8th of November」
        let monthDay: [(pattern: String, monthFirst: Bool)] = [
            (#"(?:(?:去年|今年)\s*)?(\d{1,2})\s*月\s*(\d{1,2})\s*[号日]"# + notADayAfter, true),
            (#"(?:\bon\s+)?\b("# + monthNames + #")\.?\s+(\d{1,2})(?:st|nd|rd|th)?\b(?![.,]\d)"#, true),
            (#"(?:\bon\s+)?(?:the\s+)?\b(\d{1,2})(?:st|nd|rd|th)?\s+(?:of\s+)?("# + monthNames + #")\b"#, false),
        ]
        for (pattern, monthFirst) in monthDay {
            guard let (groups, range) = capturesWithRange(pattern, text), groups.count == 2 else { continue }
            let m = monthFirst ? groups[0] : groups[1], d = monthFirst ? groups[1] : groups[0]
            guard let mm = Int(m) ?? englishMonth(m), let dd = Int(d) else { continue }
            guard var date = calendarDate(lastYear ? year - 1 : year, mm, dd) else { return nil }
            if date > today {
                guard rollBack, !thisYear, !lastYear, let earlier = calendarDate(year - 1, mm, dd) else { return nil }
                date = earlier
            }
            return (StreetClock.dayKey(date), removing(range, from: text))
        }
        // 只给日号的：「8 号」「8日」「上个月 8 号」「on the 8th」「the 8th」
        let dayOnly = [
            #"(?:(上上个?月|上个?月|这个?月|本月)\s*(?:的)?\s*)?(?<![\d.:/\-第])(?<!第 )(\d{1,2})\s*[号日]"# + notADayAfter,
            #"(?:\b(last|this)\s+month\s+)?\bon\s+the\s+(\d{1,2})(?:st|nd|rd|th)?\b"#,
            #"(?:\b(last|this)\s+month\s+)?\bthe\s+(\d{1,2})(?:st|nd|rd|th)\b"#,
        ]
        for pattern in dayOnly {
            guard let (groups, range) = capturesWithRange(pattern, text), groups.count == 2, let dd = Int(groups[1]) else { continue }
            let said = groups[0].lowercased() + (hit(#"\blast month\b"#, text) ? "last" : "") + (hit(#"\bthis month\b"#, text) ? "this" : "")
            var back = 0
            if said.contains("上上") { back = 2 } else if said.contains("上") || said.contains("last") { back = 1 }
            let explicitThis = said.contains("这") || said.contains("本") || said.contains("this")
            var (y, m) = (year, month - back)
            if m < 1 { m += 12; y -= 1 }
            guard var date = calendarDate(y, m, dd) else { return nil }
            if date > today {
                guard rollBack, back == 0, !explicitThis else { return nil }
                let (py, pm) = m == 1 ? (y - 1, 12) : (y, m - 1)
                guard let earlier = calendarDate(py, pm, dd) else { return nil }
                date = earlier
            }
            var rest = removing(range, from: text)
            rest = replacing(#"\b(?:last|this)\s+month\b"#, in: rest, with: " ")
            return (StreetClock.dayKey(date), rest)
        }
        return nil
    }

    /// 1.0 读「上周三」= 严格早于今天的最近一个周三（周四到周日说会落到本周三）。中文「上周 / 上个星期 / 上礼拜 + 星期几」说的是上一个日历周
    /// （周一起）的那一天 —— 换成那一天（`.daysAgo`）；英文 "last Wednesday" 照 1.0（口语里多半就是最近那个周三）。别的日子原样。
    static func calendarLastWeek(_ day: LedgerSentenceDay, said text: String, now: Date) -> LedgerSentenceDay {
        guard case .lastWeekday(let weekday) = day, hit(#"上(?:个)?(?:周|星期|礼拜)"#, text) else { return day }
        let cal = StreetClock.calendar
        guard let thisWeek = cal.dateInterval(of: .weekOfYear, for: now)?.start,
              let lastWeek = cal.date(byAdding: .day, value: -7, to: thisWeek) else { return day }
        let offset = (weekday + 5) % 7          // Calendar：1 = 周日 … 7 = 周六 ⇒ 周一起第几天（周一 0 … 周日 6）
        guard let target = cal.date(byAdding: .day, value: offset, to: lastWeek) else { return day }
        let n = cal.dateComponents([.day], from: StreetClock.startOfDay(target), to: StreetClock.startOfDay(now)).day ?? 0
        return n >= 1 ? .daysAgo(n) : day
    }

    /// 「下周的火车票 45」「明天的电影票 30」「next week's train ticket 45」：未来的那个词是在修饰后面那样东西（票是今天买的），
    /// 不是花钱的日子 —— 剪掉它（1.0 把整句判成 futureDate「还没发生」，清单 A1）。没有这种「X 的 + 东西」的形状 ⇒ nil。
    static func futureModifierStripped(_ text: String) -> String? {
        let zh = #"(?:明天|后天|大后天|下周[一二三四五六日天]?|下个?星期[一二三四五六日天]?|下礼拜[一二三四五六日天]?|下个?月|明年)\s*的\s*(?=[\p{Han}A-Za-z])"#
        let en = #"\b(?:tomorrow|next\s+(?:week|month|year|weekend|monday|tuesday|wednesday|thursday|friday|saturday|sunday))'s\s+(?=[A-Za-z])"#
        let stripped = replacing(en, in: replacing(zh, in: text, with: ""), with: "")
        return stripped == text ? nil : collapse(stripped)
    }

    /// 1.0 读不出的两种英文写法换成它读得出的（对方第 43 / 44 句「Sat dinner 45」「two days ago lunch 12」改前记成今天）：
    /// 写成字的「two … ten days ago」→ 数字；句首（或 on / last / this 后面）的星期缩写 Mon … Sun → 全名。
    static func spelledOutDaysNormalized(_ text: String) -> String {
        var out = text
        let numbers = ["one": "1", "two": "2", "three": "3", "four": "4", "five": "5", "six": "6", "seven": "7", "eight": "8", "nine": "9", "ten": "10"]
        if let (groups, range) = capturesWithRange(#"\b(one|two|three|four|five|six|seven|eight|nine|ten)\s+days?\s+ago\b"#, out),
           let n = numbers[groups[0].lowercased()] {
            out.replaceSubrange(range, with: "\(n) days ago")
        }
        let days = ["mon": "Monday", "tue": "Tuesday", "tues": "Tuesday", "wed": "Wednesday", "weds": "Wednesday", "thu": "Thursday",
                    "thur": "Thursday", "thurs": "Thursday", "fri": "Friday", "sat": "Saturday", "sun": "Sunday"]
        // 句首的要大写开头、后面跟着一个词（「Sat dinner 45」；「sat in traffic」是动词、「Sun 1.2」可能是店名）；on / last / this 后面的不论大小写。
        for pattern in [#"^\s*(Mon|Tues?|Weds?|Thu(?:rs?)?|Fri|Sat|Sun|MON|TUES?|WEDS?|THU(?:RS?)?|FRI|SAT|SUN)\.?(?=\s+[A-Za-z])"#,
                        #"\b(?i:on|last|this)\s+((?i:mon|tues?|weds?|thu(?:rs?)?|fri|sat|sun))\b\.?"#] {
            guard let (groups, range) = capturesWithRange(pattern, out, caseInsensitive: false),
                  let full = days[groups[0].lowercased()],
                  let r = out.range(of: groups[0], options: [.caseInsensitive], range: range) else { continue }
            out.replaceSubrange(r, with: full)
            break
        }
        return out
    }

    /// 句首「还 + 动词」的「还」是「又 / 也」（清单 B5「还买了水 3 块」「还吃了碗面 18」）：剪掉再交给 1.0（它见到「还」会把金额收起来、反问多少钱）。
    static func strippingAgainPrefix(_ text: String) -> String {
        replacing(#"^\s*(?:我)?还(?!"# + debtObjects + #")(?="# + againVerbs + #")"#, in: text, with: "")
    }

    /// 「还」后面跟着这些字时是「又 / 也」，不是还钱（与 `KeeperHandoff.directionZH` 里「还」的排除同一张表的买东西那一半）。
    static let againVerbs = #"买|吃|喝|打|去|坐|点|叫|花|加|拿|带|看|玩|交|充|订|办|续|寄|送|刷|用|请|租|修|洗|剪|做|学|报名|付了"#
    /// 「还」的对象是这些时说的是还贷 / 还卡（不是还人钱，也不是「又」）：房贷、信用卡、花呗……（清单 B5）。
    static let debtObjects = #"房贷|车贷|贷款|网贷|助学贷款|公积金|信用卡|花呗|借呗|白条|欠款|分期|账单"#

    /// 「还房贷 5000」「还了信用卡 2000」：句首还的是贷款 / 卡（W1b · 清单 B5：没联网时当一笔开销记，⛔ 不挡在「要联网」后面）。
    static func repaysADebtObject(_ text: String) -> Bool {
        hit(#"^\s*(?:我)?(?:已经)?(?:先)?还(?:了)?\s*(?:"# + debtObjects + #")"#, text)
    }

    /// 「算了」「不要了」「取消」「never mind」：整句就是不要了（W1b · 清单 A1：问「还给谁的？」时答「算了」改前记成还给一个叫「算了」的人）。
    static func isCancel(_ text: String) -> Bool {
        hit(#"^\s*(?:算了|算啦|不要了|不记了|不用了|先不(?:记|要|用)?了?|取消|别记了?|不对|没事了?|不办了)\s*(?:吧|啊|呀)?\s*[。.!！]?\s*$"#, text)
            || hit(#"^\s*(?:no|nope|cancel|never ?mind|forget it|not that|skip it|leave it)\s*[.!]?\s*$"#, text)
    }

    /// 整句只是一个金额（「15」「15 块」「£15」「大概 15 吧」「it was 15」）：问「多少钱？」时这才是在答它。
    /// W1b（清单 A1：问多少钱时说「打车 15」改前把上一笔咖啡记成 15）：带了别的东西的（「打车 15」）是新的一笔。
    static func isBareAmount(_ text: String) -> Bool {
        var rest = text
        for token in LedgerSentenceRules.amountCandidates(in: rest).map(\.token) { rest = rest.replacingOccurrences(of: token, with: " ") }
        rest = replacing(#"[£$€¥￥]|块钱|块|元|镑|英镑|左右|大概|差不多|大约|约|就|吧|啊|呀|了|是|一共|总共|共|\b(?:pounds?|quid|bucks|about|around|roughly|it was|it's|its|was|like|maybe|just|only|total|in total|gbp)\b"#,
                       in: rest, with: " ")
        return collapse(rest).trimmingCharacters(in: CharacterSet(charactersIn: " ，,。.!！?？~")).isEmpty
    }

    /// 问账里点了星期几（「上周三花了多少」「what did I spend on Wednesday」）：1.0 的时段表只有整周（「上周」），⛔ 会把「周三」丢掉答整周（清单 A2）。
    static func namesWeekday(_ text: String) -> Bool {
        hit(#"(?:周|星期|礼拜)[一二三四五六日天]|\b(?:monday|tuesday|wednesday|thursday|friday|saturday|sunday)s?\b"#, text)
    }

    /// 问账里要按「线上 / 线下」筛（「这个月线上花了多少」）：问账的条件里没有这一格，⛔ 会答成全部的合计（清单 A1）。
    static func asksOnlineFilter(_ text: String) -> Bool {
        hit(#"线上|网上|网购|线下|\b(?:online|offline)\b"#, text)
    }

    /// 「円」贴着数（「拉面 1200 円」）：1.0 的币种表没有这个字，改前落主币种（记成 £1,200）。
    static func saysYenKanji(_ text: String) -> Bool {
        hit(#"\d\s*円|円\s*\d"#, text)
    }

    // MARK: 「元」= 人民币（RULINGS H4-95，2026-11-13：没带币种的「块」跟主币种，「元」按人民币，都不反问；草稿不加换币种的口子）

    /// 本身就叫「元」的主币种：主币种是这几种时「元」就是主币种。
    static let yuanHomeCurrencies: Set<String> = ["CNY", "HKD", "TWD", "MOP"]

    /// 「火锅 200 元」的币种：金额（阿拉伯数字）后面紧跟「元 / 元钱」、句子里没有另外点名的币种 ⇒「元」算的那一种（见下，不是主币种才返回）；
    /// 别的情况 nil（照 1.0 读出来的）。1.0 把贴着数的「块 / 元」一律当主币种的说法（`LedgerSentenceRules.homeUnitBindsAnAmount`，只调不改），
    /// 引擎在 1.0 读完之后用它改写草稿的币种（`KeeperEngine.currencyFor` / `incomeDraft` / `counterpartyDraft` / 追问「多少钱？」的回答）。
    /// · 「块 / 块钱」照旧主币种（这里不管）；
    /// · 「200 元人民币」「200 元港币」：「元」后面又跟了币种名 ⇒ 不归这里（1.0 照点名的读）；句子别处点名了币种（英镑 / 日元 / ¥ / $ / € / USD…，
    ///   同 1.0 记账那一侧「这支币种是不是作为这一笔钱说出来的」的判据）⇒ nil，照点名的；
    /// · 「元旦 / 元宵 / 元素…」不是钱；中文数字接「元」（「两百元」）、「圆」「毛 / 角」「蚊」不认（W1b-NOTES「币种」那一节）。
    /// ⚠️ 电力和店的额度永远按主币种 —— 那两条规则不读币种，不经过这里。
    ///
    /// 第五批 W19（RULINGS H5-111「元」的记忆）：「元」算哪一种由 `yuan` 给（读库的那一处是 `KeeperYuanMemory.current`，
    /// 用户自己记的四种「元」里哪一种多就是哪一种；没给 = H4-95 的老办法 `KeeperYuanMemory.fallback`）。
    /// 算出来就是主币种 ⇒ nil（1.0 本来就读成主币种）；否则返回那一种（主币种英镑而台币记得多 ⇒ "TWD"；主币种台币而人民币记得多 ⇒ "CNY"）。
    /// `yuan` 只在句子里真有没点名币种的「元」时才算（不白读库）。
    static func yuanCurrency(_ text: String, home: String, yuan: @autoclosure () -> String? = nil) -> String? {
        let aliases = LedgerQueryRules.cjkCurrencyAliases.map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|")
        guard hit(#"\d\s*元(?:钱)?(?![旦宵素气老首件器])(?!\s*(?:"# + aliases + #"))"#, text, caseInsensitive: false) else { return nil }
        if hit(#"[¥￥円]"#, text, caseInsensitive: false) { return nil }
        let view = LedgerSentenceRules.brandEuroMasked(text)
        for code in LedgerSentenceRules.detectableCurrencies([home]) where LedgerSentenceRules.currencyIsSaidAsMoney(code, in: view) {
            return nil
        }
        let code = (yuan() ?? KeeperYuanMemory.fallback(home: home)).uppercased()
        return code == home.uppercased() ? nil : code
    }

    private static func calendarDate(_ year: Int, _ month: Int, _ day: Int) -> Date? {
        guard (1...12).contains(month), (1...31).contains(day) else { return nil }
        let cal = StreetClock.calendar
        var c = DateComponents()
        c.year = year; c.month = month; c.day = day
        guard let d = cal.date(from: c), cal.component(.day, from: d) == day, cal.component(.month, from: d) == month else { return nil }
        return StreetClock.startOfDay(d)
    }

    private static func englishMonth(_ name: String) -> Int? {
        let key = String(name.lowercased().prefix(3))
        return ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"].firstIndex(of: key).map { $0 + 1 }
    }

    private static func removing(_ range: Range<String.Index>, from text: String) -> String {
        var out = text
        out.replaceSubrange(range, with: " ")
        return collapse(out)
    }

    /// 「看趋势」「打开趋势」「show me the trend」→ 趋势卡。问为什么的不算。
    static func trendRequest(_ text: String) -> Bool {
        hit(#"趋势|走势|\btrends?\b"#, text) && amounts(text).isEmpty
            && !hit(#"为什么|怎么算|是什么|\bwhy\b|\bhow is\b|\bwhat is\b"#, text)
    }

    // MARK: - 小工具

    /// 第一处命中的全部捕获组 + 整个命中在原句里的范围（没命中 = nil）。捕获组的规矩同 `captures`。
    static func capturesWithRange(_ pattern: String, _ text: String, caseInsensitive: Bool = true) -> ([String], Range<String.Index>)? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: caseInsensitive ? [.caseInsensitive] : []),
              let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let whole = Range(m.range, in: text) else { return nil }
        var out: [String] = []
        if m.numberOfRanges > 1 {
            for i in 1..<m.numberOfRanges {
                if let r = Range(m.range(at: i), in: text) { out.append(String(text[r])) } else { out.append("") }
            }
        }
        return (out, whole)
    }

    /// 「我 / me」：自己（W1b：借入那几种形状里对方是自己 = 方向反了）。
    static let selfWords: Set<String> = ["我", "我自己", "自己", "我们", "me", "myself", "us"]
    /// 代词不是名字（W1b：「他还了我 200」的「他」）。
    static let pronounWords: Set<String> = ["他", "她", "它", "他们", "她们", "人家", "ta", "he", "she", "him", "her", "they", "them",
                                            "someone", "somebody"]

    /// 句子里切出来的对方：收拾过的名字；代词 / 读不出 ⇒ nil（调用方一般再 `?? ""` = 没说是谁）。
    static func named(_ raw: String) -> String? {
        guard let name = cleanName(raw) else { return nil }
        return pronounWords.contains(name.lowercased()) ? nil : name
    }

    /// 借入那几种形状里的对方：是「我 / me」⇒ nil（不是借入）；代词 / 读不出 ⇒ ""；否则名字。
    private static func borrowedCounterparty(_ raw: String) -> String? {
        guard let name = cleanName(raw) else { return "" }
        if selfWords.contains(name.lowercased()) { return nil }
        return pronounWords.contains(name.lowercased()) ? "" : name
    }

    static func hit(_ pattern: String, _ text: String, caseInsensitive: Bool = true) -> Bool {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: caseInsensitive ? [.caseInsensitive] : []) else {
            return false
        }
        return regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    /// 第一处命中的全部捕获组（没有捕获组 = 空数组；没命中 = nil）。
    static func captures(_ pattern: String, _ text: String, caseInsensitive: Bool = true) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: caseInsensitive ? [.caseInsensitive] : []),
              let m = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        var out: [String] = []
        if m.numberOfRanges > 1 {
            for i in 1..<m.numberOfRanges {
                if let r = Range(m.range(at: i), in: text) { out.append(String(text[r])) } else { out.append("") }
            }
        }
        return out
    }

    static func replacing(_ pattern: String, in text: String, with replacement: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return text }
        return regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text),
                                              withTemplate: NSRegularExpression.escapedTemplate(for: replacement))
    }

    /// 连续空白折成一个、首尾去空白。
    static func collapse(_ text: String) -> String {
        text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    /// 名字收拾一下：去首尾标点 / 空白 / 「的」；空了就 nil。
    static func cleanName(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: CharacterSet(charactersIn: " 　，,。.!！?？:：「」“”\"'的"))
        return trimmed.isEmpty ? nil : trimmed
    }

    /// 1…20 的小整数：阿拉伯数字、中文数字（一…十、十一…二十）、英文 one…ten。
    static func smallNumber(_ raw: String) -> Int? {
        let s = raw.trimmingCharacters(in: .whitespaces).lowercased()
        if let n = Int(s) { return n }
        let en = ["one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10]
        if let n = en[s] { return n }
        let zh: [Character: Int] = ["一": 1, "二": 2, "两": 2, "三": 3, "四": 4, "五": 5, "六": 6, "七": 7, "八": 8, "九": 9]
        let chars = Array(s)
        if chars.count == 1 {
            if chars[0] == "十" { return 10 }
            return zh[chars[0]]
        }
        if chars.count == 2 {
            if chars[0] == "十", let u = zh[chars[1]] { return 10 + u }
            if let t = zh[chars[0]], chars[1] == "十" { return t * 10 }
        }
        return nil
    }
}
