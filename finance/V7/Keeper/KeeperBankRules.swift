//
//  KeeperBankRules.swift
//  finance · v7 掌柜（R2 修轮：问账接钱庄读口）
//
//  问句里点到钱庄的事 —— 欠条（欠我 / 我欠 / 借给 / 还了…）、报销（没报 / 垫付）、金库（存了 / 目标）、
//  进账（工资 / 利息…）—— 由这一层**纯规则**认出来，交给 `KeeperBankAnswers` 按 E3 的钱庄读口答。
//  ⛔ 不进模型、不进 `LedgerQueryEngine`：后者按 `countsTowardSpending` 过滤，v7 的往来族全是 false，
//  「老王还欠我多少」「还有多少没报」会答成空的（T-NOTES ⑤-5）。
//  `KeeperEngine.resolve` 在「接上一句 / v7 判据 / 1.0 路由」**之前**先过这一层；模型那条路（`KeeperModelPort`）一个字没动。
//
//  三道闸（顺序有意义）：
//  1. 像在问：问号、吗 / 呢 / 多少 / 谁 / 哪些 / 有没有 / 还没…、how much / who / which、句首 does / did / show…；
//     或者整句就是「金库」「欠条」这种名词。⚠️ 带金额的句子只认强问句（`KeeperRules.isQuestion`）——
//     「工资 3200」「还了 200」「借给小李 200」「小李还了我 200」是记一笔，⛔ 别抢。
//  2. 说到电力 / 额度的不接（「电力还剩多少」「额度还差多少」归 v7 判据那一层）。
//  3. 五类关键词，先命中的赢：报销 → 欠条 → 金库 → 进账 → 钱庄。金库 / 进账 / 钱庄另有「花掉」否决
//    （「工资花了多少」「how much did I spend…」是问花掉，交回原路）。
//
//  欠条点名：先在账上的人名里找（最长的赢；拉丁字母按整词，同 `KeeperRules.mentionedShop`）；找不到再按问句的形状切名字
//  （「X 还欠我多少」「我欠 X 多少」「X 的欠条」「借给 X 的」「how much does X owe me」…，切法同 `KeeperRules` 的
//  `captures` + `cleanName`）：切出「谁 / 别人 / who / anyone」这类泛指 ⇒ 问合计；切出一个账上没有的名字 ⇒ 查无此人
//  （如实说没有这个人的欠条，⛔ 不猜成账上最像的那个人）。
//
//  时段（K1）：点名问人、合计、报销也认时段词 ——「上个月阿明欠我多少」「上个月还有多少没报」= 按那个时段末的状态答；
//  另认点名的月份（「10 月金库存了多少」「in October」，`KeeperBankPeriod.month`）；认不出时段照旧答现在。
//  「上个月呢」接着欠条 / 报销的答案也换时段（`KeeperBankAsk.with(period:)`）。
//
//  ⚠️ 这一层只回答「这句话在问钱庄的哪件事」，⛔ 不读库（库里的名字由调用方读好放进 `KeeperBankLexicon`）、不出文案。
//

import Foundation

// MARK: - 问的是什么

/// 钱庄问话的时段（K1）：1.0 认得的相对时段（本期 / 上期 / 上周 / 今年…，`LedgerQueryRules.periodPrior`），
/// 或者点名的一个月（「10 月」「十月」「in October」—— 1.0 的 `LedgerQueryPeriod` 没有这一档）。
/// 区间、标题怎么落由 `KeeperBankAnswers.range` / `periodLabel` 定（点名的月 = 离现在最近、不在将来的那个自然月）。
enum KeeperBankPeriod: Equatable {
    case relative(LedgerQueryPeriod)
    /// 1…12；`lastYear` = 句子里说了「去年 / last year」（去年那个月，不是离现在最近的那个）。
    case month(Int, lastYear: Bool = false)

    /// 常用的几档写短一点（单测与 `with(period:)` 的调用点照旧写 `.thisPeriod`）。
    static let thisPeriod = KeeperBankPeriod.relative(.thisPeriod)
    static let lastPeriod = KeeperBankPeriod.relative(.lastPeriod)
    static let thisYear = KeeperBankPeriod.relative(.thisYear)
}

/// 掌柜认出来的一句钱庄问话。
enum KeeperBankAsk: Equatable {

    /// 欠条的哪一边。
    enum Side: Equatable { case owedToMe, iOwe }

    /// 欠条 · 点名（`name` = 账上的写法）；`side` = 句子里说了哪一边（「阿明欠我」/「我欠小王」），没说 = nil；
    /// `period` = 按那个时段末的状态答（「上个月阿明欠我多少」，K1），nil = 现在。
    case iouPerson(name: String, side: Side?, period: KeeperBankPeriod? = nil)
    /// 欠条 · 点了一个账上没有的名字（查无此人）。
    case iouUnknown(name: String)
    /// 欠条 · 合计（`side` nil = 两边都要：「欠条」「IOUs」）；`period` 同上（「上个月谁欠我钱」）。
    case iouTotals(side: Side?, period: KeeperBankPeriod? = nil)
    /// 欠条 · 一段时间里收回来的（`moneyIn`）/ 还出去的（20 屏黑块「本月收回 £24 · 还了 £200」）。
    case iouFlow(moneyIn: Bool, period: KeeperBankPeriod)
    /// 报销 · 等打款的（`merchant` = 句子里点到的那一家，没点 = 全部）；`period` = 按那个时段末答（「上个月还有多少没报」）。
    case claims(merchant: String?, period: KeeperBankPeriod? = nil)
    /// 金库：`goal` = 点名的目标；`period` = 问的是一段时间的存取（nil = 问现在一共存了多少）；`wantsLeft` = 问「还差多少」。
    case vault(goal: String?, period: KeeperBankPeriod?, wantsLeft: Bool)
    /// 进账 · 一段时间（`source` nil = 全部来源）。
    case income(source: IncomeSource?, period: KeeperBankPeriod)
    /// 下次发工资。
    case nextPayday
    /// 钱庄一句话（招牌上那几个数）。
    case overview

    /// 「上个月呢」「这个月呢」：只换时段。欠条点名 / 合计、报销换成「那个时段末的状态」（K1）；
    /// 某一个目标、查无此人、下次工资、钱庄一句话没有时段可换 ⇒ nil。
    func with(period: KeeperBankPeriod) -> KeeperBankAsk? {
        switch self {
        case .income(let source, _):            return .income(source: source, period: period)
        case .vault(nil, _, _):                 return .vault(goal: nil, period: period, wantsLeft: false)
        case .iouFlow(let moneyIn, _):          return .iouFlow(moneyIn: moneyIn, period: period)
        case .iouPerson(let name, let side, _): return .iouPerson(name: name, side: side, period: period)
        case .iouTotals(let side, _):           return .iouTotals(side: side, period: period)
        case .claims(let merchant, _):          return .claims(merchant: merchant, period: period)
        default:                                return nil
        }
    }

    /// 这一问带着的时段（换人接着问「阿明呢」时沿用）。
    var period: KeeperBankPeriod? {
        switch self {
        case .iouPerson(_, _, let p), .iouTotals(_, let p), .claims(_, let p), .vault(_, let p, _): return p
        case .iouFlow(_, let p), .income(_, let p): return p
        case .iouUnknown, .nextPayday, .overview: return nil
        }
    }
}

// MARK: - 账上的名字（调用方读好放进来）

/// 判据要的库里的名字：欠条上的人、等打款的报销是哪几家、金库目标。⛔ 这一层不读库。
struct KeeperBankLexicon: Equatable {
    /// 欠条上出现过的人（借出 / 借入 / AA，含已经结清的；不含报销）。
    var people: [String] = []
    /// 等打款的报销的商户（「Uber 报销到了吗」只看那一家）。
    var claimMerchants: [String] = []
    /// 金库目标（没归档的）。
    var goals: [String] = []

    /// 报销那一行屏上写的「谁」（20 屏「公司 · 报销」/ UI-SPEC §12.1 "Work"）：两种语言的叫法都认。
    static let companyNames = ["公司", "Work"]

    func person(in text: String) -> String? { KeeperBankRules.longestMention(of: people, in: text) }
    func goal(in text: String) -> String? { KeeperBankRules.longestMention(of: goals, in: text) }
    func claimMerchant(in text: String) -> String? { KeeperBankRules.longestMention(of: claimMerchants, in: text) }
    func mentionsCompany(_ text: String) -> Bool {
        KeeperBankRules.longestMention(of: Self.companyNames, in: text) != nil
    }
}

// MARK: - 判据

enum KeeperBankRules {

    // MARK: 入口

    /// 一句话 → 钱庄问话（不是 = nil，交回掌柜原来的路）。`lexicon` 只在前两道闸都过了、而且句子里有钱庄的词时才读。
    static func parse(_ text: String, lexicon: () -> KeeperBankLexicon) -> KeeperBankAsk? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // 第四轮 W1b（清单 A1）：问怎么办（「怎么记工资？」「How do I add a savings goal?」）、请掌柜记一笔（「Can you log that I lent Tom 50?」）
        // 都不是在问钱庄的数 —— 改前前两句答成进账卡 / 金库卡、第三句答「钱庄里没有跟 Tom 的欠条」。
        guard !t.isEmpty, isAsking(t), !mentionsPowerOrLimit(t), !asksHowTo(t), !asksToLog(t) else { return nil }

        let claimWord = KeeperRules.hit(claimPattern, t)
        let iouWord = KeeperRules.hit(iouPattern, t)
        let vaultWord = KeeperRules.hit(vaultPattern, t)
        let incomeWord = KeeperRules.hit(incomePattern, t) || KeeperRules.hit(incomeTriggerExtra, t)
        let bankWord = KeeperRules.hit(bankPattern, t)
        let goalHint = KeeperRules.hit(goalHintPattern, t)
        // 一个钱庄的词都没有、也不可能点到目标名 ⇒ 不读库，直接放行。
        guard claimWord || iouWord || vaultWord || incomeWord || bankWord || goalHint else { return nil }
        let lex = lexicon()

        // ① 报销（「还有多少没报」「Uber 报销到了吗」；「上个月还有多少没报」= 上个月末那时候等打款的，K1）。
        if claimWord { return .claims(merchant: lex.claimMerchant(in: t), period: period(in: t)) }

        // ② 欠条。「公司还欠我多少」= 报销那一栏（20 屏的「谁」写的是公司）。
        if iouWord {
            if lex.mentionsCompany(t), lex.person(in: t) == nil {
                return .claims(merchant: lex.claimMerchant(in: t), period: period(in: t))
            }
            return iouAsk(t, lex)
        }

        let spending = KeeperRules.hit(spendingVeto, t)

        // ③ 金库（「金库有多少」「这个月存了多少」「10 月金库存了多少」「日本机票还差多少」）。
        let goal = lex.goal(in: t)
        if !spending, vaultWord || (goal != nil && goalHint) {
            if let goal { return .vault(goal: goal, period: nil, wantsLeft: KeeperRules.hit(wantsLeftPattern, t)) }
            return .vault(goal: nil, period: period(in: t), wantsLeft: false)
        }

        // ④ 进账（「这个月进账多少」「上个月工资多少」「10 月进账多少」「工资什么时候到」）。
        if !spending, incomeWord {
            let source = incomeSource(t)
            if source == .salary, KeeperRules.hit(whenPattern, t) { return .nextPayday }
            return .income(source: source, period: period(in: t) ?? .thisPeriod)
        }

        // ⑤ 钱庄一句话（「钱庄怎么样」「what's in the bank」）。
        if !spending, bankWord { return .overview }
        return nil
    }

    /// 接着上一个钱庄答案说的话：「上个月呢」（换时段）、「阿明呢」（换人）、「日本机票呢」（换目标）、「利息呢」（换来源）。
    /// 不是接着说的 = nil（再交给 `parse`）。
    static func followUp(_ text: String, last: KeeperBankAsk, lexicon: () -> KeeperBankLexicon) -> KeeperBankAsk? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        if KeeperRules.isPeriodOnlyFollowUp(t), let period = LedgerQueryRules.periodPrior(t) {
            return last.with(period: .relative(period))
        }
        // 「10 月呢」「and October?」：只点了一个月（K1；1.0 的 `isPeriodOnlyFollowUp` 认不得月份名）。
        // 账上正好有人 / 目标叫 June、May 的，让给下面的换人 / 换目标。
        if t.count <= 20, let m = namedMonth(in: t, bareEnglish: true), isBareFollowUp(t, removing: monthWords),
           lexicon().person(in: t) == nil, lexicon().goal(in: t) == nil {
            return last.with(period: .month(m.month, lastYear: m.lastYear))
        }
        // 换人 / 换目标 / 换来源：整句只剩那个新说法（加上「呢 / 吗 / and / what about」和时段词），
        // 「阿明呢」「日本机票呢」「上个月利息呢」「and Ming?」。⚠️ 多说了别的就不是接着说（「工资什么时候到」是问下次工资，
        // ⛔ 别因为上一问是进账就读成「换成工资」）—— 交回 `parse` 整句重认。
        guard t.count <= 16, isAsking(t), !mentionsPowerOrLimit(t) else { return nil }
        switch last {
        case .iouPerson, .iouTotals, .iouUnknown:
            if let person = lexicon().person(in: t), isBareFollowUp(t, removing: NSRegularExpression.escapedPattern(for: person)) {
                // 换人沿用上一问的时段（「上个月谁欠我钱」→「阿明呢」= 上个月末的阿明），这一句自己说了时段就用这一句的。
                return .iouPerson(name: person, side: side(of: t), period: period(in: t) ?? last.period)
            }
        case .vault:
            if let goal = lexicon().goal(in: t), isBareFollowUp(t, removing: NSRegularExpression.escapedPattern(for: goal)) {
                return .vault(goal: goal, period: nil, wantsLeft: false)
            }
        case .income(_, let lastPeriod):
            if let source = incomeSource(t), isBareFollowUp(t, removing: incomeSourceWords) {
                return .income(source: source, period: period(in: t) ?? lastPeriod)
            }
        default:
            break
        }
        return nil
    }

    /// 剪掉新说法（`removing` 是正则）、语气词、连接词和时段词之后什么都不剩 ⇒ 这句只是在接着上一问换一样东西。
    static func isBareFollowUp(_ t: String, removing pattern: String) -> Bool {
        var rest = KeeperRules.replacing(pattern, in: t, with: " ")
        rest = KeeperRules.replacing(#"(?:那|那么|呢|吗|的|呀|啊|？|\?|！|!|。|\.|,|，|:|：)|\b(?:and|what about|how about|then)\b"#,
                                     in: rest, with: " ")
        rest = KeeperRules.replacing(#"(?:上上个月|上个月|这个月|本月|上月|今年|去年|这周|本周|上周|今天|昨天)|\b(?:last|this|month|week|year|today|yesterday)\b"#,
                                     in: rest, with: " ")
        return KeeperRules.collapse(rest).isEmpty
    }

    /// `incomeSource` 认的那几类说法（接着问「利息呢」时剪掉用）。
    static let incomeSourceWords = #"工资|薪水|薪资|发薪|月薪|利息|转账|卖东西|\bsalary\b|\bwages?\b|\bpay ?checks?\b|\bpay ?cheques?\b|\bpay ?day\b|\binterest\b|\btransfers?\b|\bsales?\b"#

    // MARK: 闸 1：像在问

    /// 像不像在问 / 在查。带金额的句子只认强问句（见文件头）。
    static func isAsking(_ t: String) -> Bool {
        if !KeeperRules.amounts(t).isEmpty { return KeeperRules.isQuestion(t) }
        return KeeperRules.isQuestion(t) || KeeperRules.hit(zhAskPattern, t)
            || KeeperRules.hit(enAskPattern, t) || isBareNoun(t)
    }

    static let zhAskPattern = #"(?:谁|哪些|哪个|哪位|哪几|哪天|几号|有没有|是不是|还没|没还|了没|查一下|查查|查下|看看|看一下|看下|告诉我|说说|列一下|列出|算一下|算算)"#
    static let enAskPattern = #"^\s*(?:does|did|has|have|is|are|do|can|will|any|show|list|tell me|check)\b|\b(?:who|whom|whose|which|where)\b"#

    /// 整句就是一个钱庄的名词（「金库」「欠条」「IOUs」）也当在查。⚠️「报销」「收入」「bank」不收：
    /// 草稿卡挂着时它们更像是在改那一张（「报销」= 贴报销），掌柜条上单说「bank」也说不清是哪件事。
    static let bareNouns: Set<String> = ["金库", "欠条", "进账", "钱庄", "存款", "我的欠条", "我的金库",
                                         "vault", "the vault", "my vault", "iou", "ious", "my ious", "income", "savings", "my savings"]

    static func isBareNoun(_ t: String) -> Bool {
        let core = t.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " 　，,。.!！?？:：·"))
        return bareNouns.contains(KeeperRules.collapse(core))
    }

    // MARK: 闸 2：电力 / 额度

    static func mentionsPowerOrLimit(_ t: String) -> Bool {
        KeeperRules.mentionsPower(t) || KeeperRules.mentionsLimit(t)
    }

    // MARK: 闸 2½（W1b）：问怎么办、请掌柜记一笔

    /// 问「怎么 / 如何 + 记 / 设 / 加…」「how do I / how to」（帮助题）。「怎么样」不算（「钱庄怎么样」照旧答一句）。
    static func asksHowTo(_ t: String) -> Bool {
        KeeperRules.hit(#"(?:怎么|如何|怎样|咋)(?!样|么样)\s*(?:才能|能|可以|去|才)?\s*(?:记|设|加|添|用|弄|办|开|关|改|删|录|填|建|存|取|导|撤|订|算|查|看|找|写|标|贴|做|操作)"#, t)
            || KeeperRules.hit(#"\bhow\s+(?:do|can|could|should|would)\s+(?:i|we|you)\b|\bhow\s+to\b|\bwhere\s+(?:do|can|should)\s+i\b"#, t)
    }

    /// 请掌柜记一笔（「Can you log that I lent Tom 50?」「帮我记一下借给小李 200」）：是记账，不是问钱庄。
    static func asksToLog(_ t: String) -> Bool {
        KeeperRules.hit(#"^\s*(?:please\s+)?(?:can|could|would|will)\s+you\s+(?:please\s+)?(?:log|record|add|note|put down|write down|track|save)\b|^\s*(?:please\s+)?(?:log|record)\s+(?:that|this)\b"#, t)
            || KeeperRules.hit(#"(?:帮我|给我|麻烦|请)\s*(?:记|录)(?:一下|一笔|上)?"#, t)
    }

    // MARK: 闸 3：关键词

    static let claimPattern = #"报销|没报|未报|垫付|垫的|垫了|垫钱|\bclaims?\b|\breimburs\w*|\bexpensed\b"#
    /// ⚠️「还」太常见（还有 / 还剩 / 还是），只收成词的几种；「欠费」不是欠条。
    static let iouPattern = #"欠(?!费)|借给|借出|借入|借的|借了|借我|还我|还给|还钱|还清|还完|还了没|还了吗|还了多少|还没还|没还|收回|\bowes?\b|\bowed\b|\bowing\b|\bIOUs?\b|\blent\b|\blend\b|\bloans?\b|\bborrow(?:ed|ing)?\b|\bpaid (?:\w+ )?back\b|\bpay (?:\w+ )?back\b|\brepaid\b|\bdebts?\b|\bg[eo]t(?:ten)? back\b"#
    static let vaultPattern = #"金库|存款|存了|存着|存的钱|存进|存到|攒了|攒的|攒钱|存钱|目标|\bvault\b|\bsav(?:ed|ings?)\b|\bgoals?\b|\bput aside\b|\bset aside\b|\bstashed\b"#
    /// 点到目标名时，这些词说明在问进度（「日本机票还差多少」「Japan flights: how much left?」）。
    static let goalHintPattern = #"存|攒|差|目标|进度|到了|多少|多久|几个月|呢|\bleft\b|\bto go\b|\bsaved\b|\bprogress\b|\breach\w*|\bhow much\b|\bhow long\b|\bgoal\b"#
    static let wantsLeftPattern = #"还差|差多少|差几|还要存|还缺|多久|几个月|\bleft\b|\bto go\b|\bremaining\b|\bshort\b|\bhow long\b|\bhow far\b"#
    static let incomePattern = #"进账|收入|入账|进了多少|赚了|挣了|赚的|挣的|工资|薪水|薪资|月薪|发工资|发薪|利息|红包|奖金|\bincome\b|\bsalary\b|\bwages?\b|\bpay ?day\b|\bpay ?checks?\b|\bpay ?cheques?\b|\binterest\b|\bearn(?:ed|ings|t)?\b|\bg[eo]t paid\b|\bmoney (?:in|coming in)\b"#
    /// 进账的另几种问法（别人转进来、卖东西）。⚠️ 裸「转账」「二手」不当进账的信号（「转账手续费」「二手车多少钱」），
    /// 只在已经认出是进账之后用来分来源（`incomeSource`）。
    static let incomeTriggerExtra = #"转给我|转我|给我转|打给我|转来|卖东西|卖了多少|卖掉|\bsent me\b|\btransferred me\b|\bsold\b"#
    static let bankPattern = #"钱庄|\bthe bank\b|\bmy bank\b|^\s*bank\b"#
    /// 问的是花掉（交回 `LedgerQueryEngine` 那条路）。
    static let spendingVeto = #"花了|花掉|花在|花多少|花的|消费|开销|开支|\bspen[dt]\w*|\bcosts?\b|\bsaved? on\b|\bsaves on\b"#
    static let whenPattern = #"什么时候|哪天|几号|下次|下一次|下个|多久|\bwhen\b|\bnext\b|\bhow long\b"#

    /// 问的是哪一种进账（nil = 全部）。比 `KeeperRules.incomeSource` 多认「转账」「卖东西」这两种问法。
    static func incomeSource(_ t: String) -> IncomeSource? {
        if KeeperRules.hit(#"工资|薪水|薪资|发薪|月薪|\bsalary\b|\bwages?\b|\bpay ?checks?\b|\bpay ?cheques?\b|\bpay ?day\b|\bg[eo]t paid\b"#, t) { return .salary }
        if KeeperRules.hit(#"利息|\binterest\b"#, t) { return .interest }
        if KeeperRules.hit(#"转账|转给我|转我|给我转|打给我|转来|\btransfers?\b|\bsent me\b"#, t) { return .transfer }
        if KeeperRules.hit(#"卖东西|卖了|卖掉|卖出|二手|\bsold\b|\bsales?\b"#, t) { return .sale }
        return nil
    }

    // MARK: 欠条

    static func iouAsk(_ t: String, _ lex: KeeperBankLexicon) -> KeeperBankAsk {
        let side = side(of: t)
        let when = period(in: t)
        // 点名 / 合计带了时段 = 按那个时段末的状态答（K1：「上个月阿明欠我多少」）；查无此人不管时段（账上根本没有这个人）。
        if let person = lex.person(in: t) { return .iouPerson(name: person, side: side, period: when) }
        if let said = saidName(t), !isWildcard(said) { return .iouUnknown(name: said) }
        if let moneyIn = flow(t) { return .iouFlow(moneyIn: moneyIn, period: when ?? .thisPeriod) }
        return .iouTotals(side: side, period: when)
    }

    // MARK: 时段（K1）

    /// 句子里说的时段：先认点名的月（`namedMonth`；1.0 的时段表没有这一档），再认 1.0 的相对时段
    /// （`LedgerQueryRules.periodPrior`：这个月 / 上个月 / 上周 / 今年…）。都没有 = nil（调用方照「现在」或本期答）。
    static func period(in t: String) -> KeeperBankPeriod? {
        if let m = namedMonth(in: t) { return .month(m.month, lastYear: m.lastYear) }
        return LedgerQueryRules.periodPrior(t).map { .relative($0) }
    }

    /// 点名的月份：中文「10 月」「10月份」「十月」「十二月」；英文要带介词（in / for / during / of / over / last / throughout + 月名或缩写，
    /// 「in October」「end of Oct」），免得把叫 Jan / May / June 的人、句首的 May 当成月份 —— 只有接着问的整句就是一个月名时
    /// （`bareEnglish`：「October?」「and Oct?」）才认裸月名。「10 月 20 号」这种点到哪一天的不认（不支持具体某天，交回去照现在答）。
    /// 同一句里有「去年 / last year」= 去年那个月。
    static func namedMonth(in t: String, bareEnglish: Bool = false) -> (month: Int, lastYear: Bool)? {
        let lastYear = KeeperRules.hit(#"去年|上一年|\blast year\b|\bprevious year\b"#, t)
        if let m = KeeperRules.captures(zhDigitMonth, t)?.first, let n = Int(m), (1...12).contains(n) { return (n, lastYear) }
        if let m = KeeperRules.captures(zhNumeralMonth, t)?.first, let n = zhMonthNumber(m) { return (n, lastYear) }
        if let m = KeeperRules.captures(enMonthAfterPreposition, t)?.first, let n = enMonthNumber(m) { return (n, lastYear) }
        if bareEnglish, let m = KeeperRules.captures(enBareMonth, t)?.first, let n = enMonthNumber(m) { return (n, lastYear) }
        return nil
    }

    /// 「10 月」「10月份」；后面跟着「20 号 / 20 日」的不认；前面紧挨着数字 / 小数点的不认（「1.10 月」「2026.10」）。
    static let zhDigitMonth = #"(?<![\d.．/\-])(1[0-2]|0?[1-9])\s*月(?!\s*(?:\d{1,2}|[一二三四五六七八九十]{1,3})\s*[号日])"#
    /// 「十月」「十一月」「三月」；「三个月」中间夹着「个」，本来就不中。
    static let zhNumeralMonth = #"(?<![一二三四五六七八九十零两几])(十[一二]?|[一二三四五六七八九])月(?!\s*(?:\d{1,2}|[一二三四五六七八九十]{1,3})\s*[号日])"#
    static let enMonthNames = #"january|february|march|april|may|june|july|august|september|october|november|december|jan|feb|mar|apr|jun|jul|aug|sept|sep|oct|nov|dec"#
    static let enMonthAfterPreposition = #"\b(?:in|for|during|of|over|last|throughout)\s+(?:the\s+month\s+of\s+)?("# + enMonthNames + #")\b"#
    static let enBareMonth = #"\b("# + enMonthNames + #")\b"#
    /// 接着问时剪掉的那一截（`isBareFollowUp` 用）：月份本身、它前面的介词和「去年 / 今年」。
    static let monthWords = #"(?:去年|今年)?\s*(?:(?:1[0-2]|0?[1-9])\s*月份?|(?:十[一二]?|[一二三四五六七八九])月份?)|\b(?:(?:in|for|during|of|over|last|throughout)\s+)?(?:the\s+month\s+of\s+)?(?:"# + enMonthNames + #")\b"#

    static func zhMonthNumber(_ s: String) -> Int? {
        let table: [String: Int] = ["一": 1, "二": 2, "三": 3, "四": 4, "五": 5, "六": 6, "七": 7, "八": 8, "九": 9,
                                    "十": 10, "十一": 11, "十二": 12]
        return table[s]
    }

    static func enMonthNumber(_ s: String) -> Int? {
        let key = String(s.lowercased().prefix(3))
        let names = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
        return names.firstIndex(of: key).map { $0 + 1 }
    }

    /// 句子说的是哪一边：「欠我 / 借给 / 收回 / owes me / lent」= 别人欠我；「我欠 / 欠谁 / 问 X 借 / I owe / borrowed」= 我欠别人。
    /// 两边都说了或都没说 = nil。
    static func side(of t: String) -> KeeperBankAsk.Side? {
        // K1：问过去的时段会说过去时（「who owed me at the end of last month」「what did I owe Wang」），多认 owed me / I owed。
        // 第四轮 W1b · WIN-028（总控 11-14）：被动的 "was I owed / I was owed / am I owed / owed to me" 是**别人欠我** ——
        // 改前「I owed」那一条先把它读成「我欠别人」，「How much was I owed at the end of October?」答成「As of 31 Oct, you didn't owe anyone.」（方向反了）。
        let passive = KeeperRules.hit(#"\b(?:was|am|were|are|is)\s+(?:i|we)\s+owed\b|\b(?:i|we)\s+(?:was|am|were|are|have been|had been)\s+owed\b|\bowed\s+to\s+(?:me|us)\b"#, t)
        let owed = passive || KeeperRules.hit(#"欠我|欠你|还我|还给我|还了我|收回|借给|借出|\bowes? me\b|\bowe me\b|\bowed (?:to )?me\b|\b(?:paid|pay) me back\b|\blent\b|\blend\b|\bloaned\b|\bg[eo]t back\b"#, t)
        let owe = !passive && KeeperRules.hit(#"我(?:现在|目前|一共|总共|到底|都|也|还)*欠|欠谁|还给(?!我)|借入|(?:问|找|向|跟).{0,8}借|\bi (?:still )?owed?\b|\b(?:do|did) i (?:still )?owe\b|\bborrow(?:ed|ing)?\b"#, t)
        switch (owed, owe) {
        case (true, false): return .owedToMe
        case (false, true): return .iOwe
        default:            return nil
        }
    }

    /// 没点名时问的是不是「收回来的 / 还出去的」（「这个月收回多少」「这个月还了多少」）。
    /// 带「没 / 还没 / 欠 / owe / still」的是在问还欠着的（合计），⛔ 不是流水。
    static func flow(_ t: String) -> Bool? {
        guard !KeeperRules.hit(#"没|欠|\bowe|\bstill\b"#, t) else { return nil }
        if KeeperRules.hit(#"收回|收到|还我|还给我|还了我|\bg[eo]t(?:ten)? back\b|\b(?:paid|pay) me back\b|\breceived\b|\bcame back\b"#, t) { return true }
        if KeeperRules.hit(#"我还了|还了多少|还出去|还掉|\brepaid\b|\bpaid back\b|\bi paid\b"#, t) { return false }
        return nil
    }

    // MARK: 名字

    /// 问句的形状里切出来的名字（账上不一定有）。顺序有意义：「借给 X 的」「问 X 借的」「我欠 X」先于「X 欠我」。
    static let zhNameShapes: [String] = [
        #"借给\s*([^\s\d£$€¥，,。？?！!的]{1,8}?)\s*(?:的|那|多少|几|$)"#,
        #"(?:问|找|向|跟)\s*([^\s\d£$€¥，,。？?！!借的]{1,8}?)\s*借(?:的|了|来|过)"#,
        #"我(?:现在|目前|一共|总共|到底|都|也|还)*欠(?:了)?\s*([^\s\d£$€¥，,。？?！!]{1,8}?)\s*(?:多少|几|的|钱|吗|么|呢|啥|什么|？|\?|$)"#,
        #"^\s*([^\s\d£$€¥，,。？?！!]{1,10}?)\s*(?:现在|目前|一共|总共|到底|都|也|还)*\s*欠(?:我|你)"#,
        #"跟\s*([^\s\d£$€¥，,。？?！!的]{1,8}?)\s*(?:之间)?的(?:欠条|账|帐|借还|钱)"#,
        #"([^\s\d£$€¥，,。？?！!的]{1,8}?)的欠条"#,
        #"^\s*([^\s\d£$€¥，,。？?！!]{1,8}?)\s*(?:把钱)?(?:还了吗|还了没有?|还没还|还钱了[吗没]|还清了[吗没]|还完了[吗没]|还我了[吗没]|还给我了[吗没])"#,
    ]

    static let enNameShapes: [String] = [
        #"\bhow much (?:does|do|did|will) ([\p{L}'’\-]+) (?:still )?owe\b"#,
        #"^\s*(?:does|did|do|will) ([\p{L}'’\-]+) (?:still )?owe\b"#,
        #"\b([\p{L}'’\-]+) (?:still )?owes me\b"#,
        #"\bwhat (?:does|do|did) ([\p{L}'’\-]+) owe\b"#,
        #"\b(?:do|did) i (?:still )?owe ([\p{L}'’\-]+)\b"#,
        #"\bi (?:still )?owe ([\p{L}'’\-]+)\b"#,
        #"\b(?:has|did) ([\p{L}'’\-]+) (?:paid|pay|paying) (?:me )?back\b"#,
        #"\b([\p{L}'’\-]+)['’]s IOUs?\b"#,
        #"\bIOUs? (?:with|from|for|to) ([\p{L}'’\-]+)\b"#,
        #"\b(?:lent|loaned) ([\p{L}'’\-]+)\b"#,
        #"\bborrow(?:ed)? (?:\w+ )?from ([\p{L}'’\-]+)\b"#,
    ]

    /// 第一个对得上形状的名字（收拾过：去掉「这个月 / 现在 / 还 / 我的 / 的」这类前后缀）。
    static func saidName(_ t: String) -> String? {
        for p in zhNameShapes {
            if let m = KeeperRules.captures(p, t)?.first, let name = cleanSaid(m) { return name }
        }
        for p in enNameShapes {
            if let m = KeeperRules.captures(p, t)?.first, let name = KeeperRules.cleanName(m) { return name }
        }
        return nil
    }

    /// 中文名字两头的时段 / 副词 / 查看动词 / 物主词剪掉（「这个月老王」→ 老王，「看看我」→ 我）。
    static func cleanSaid(_ raw: String) -> String? {
        guard var s = KeeperRules.cleanName(raw) else { return nil }
        let affixes = ["这个月", "上个月", "本月", "上月", "今年", "去年", "这周", "上周", "今天", "昨天",
                       "现在", "目前", "一共", "总共", "到底", "一直", "看看", "看一下", "查一下", "查查", "告诉我", "列一下",
                       "还有", "我的", "都", "也", "还", "查", "看", "那", "的"]
        var changed = true
        while changed {
            changed = false
            for a in affixes {
                if s.hasPrefix(a), s.count > a.count { s.removeFirst(a.count); changed = true }
                if s.hasSuffix(a), s.count > a.count { s.removeLast(a.count); changed = true }
            }
            s = s.trimmingCharacters(in: .whitespaces)
        }
        return s.isEmpty ? nil : s
    }

    static let zhWildcards: Set<String> = ["谁", "别人", "人家", "大家", "有人", "他", "她", "它", "他们", "她们", "朋友", "朋友们",
                                           "同事", "同事们", "我", "你", "我们", "所有", "全部", "所有人", "这些", "那些",
                                           "多少", "几", "什么", "啥", "钱"]
    static let enWildcards: Set<String> = ["who", "whom", "anyone", "anybody", "everyone", "everybody", "people", "someone",
                                           "somebody", "they", "them", "he", "she", "him", "her", "it", "me", "i", "you",
                                           "us", "we", "my", "the", "a", "an", "all", "anything", "everything", "much",
                                           "many", "what", "still", "money", "others", "friends", "now", "this", "that",
                                           "back", "any", "some"]

    /// 泛指（谁 / 别人 / who / anyone…）：问的是合计，不是一个人。
    static func isWildcard(_ name: String) -> Bool {
        let n = name.lowercased()
        if zhWildcards.contains(n) || enWildcards.contains(n) { return true }
        return KeeperRules.hit(#"谁|哪|别人|大家|有人|他们|她们"#, n)
    }

    /// 一串库里的名字在句子里出现了哪一个（最长的赢）。拉丁字母的名字按整词认（「Li」不吃「Lily」，同 `KeeperRules.mentionedShop`）；
    /// 中文名至少两个字（单字名会被「明天」「王府井」这种词误吃）。
    static func longestMention(of names: [String], in text: String) -> String? {
        var best: String?
        let lowered = text.lowercased()
        for raw in names {
            let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            if name.first?.isASCII == true || name.last?.isASCII == true {
                guard LedgerSentenceRules.occursAsWord(name, in: text, boundary: .latinLetters) else { continue }
            } else {
                guard name.count >= 2, lowered.contains(name.lowercased()) else { continue }
            }
            if best == nil || name.count > (best?.count ?? 0) { best = name }
        }
        return best
    }
}
