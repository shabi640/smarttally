//
//  KeeperHandoff.swift
//  finance · v7 AI 接口批 · 第四轮 W1a：联网时放手的闸（RULINGS H1-78；审查清单 A1 的改法、B2）
//
//  联网（同意了且订阅着，`brain == .cloud`）时，一句话进掌柜引擎之前先过这一道纯函数（`route`）：
//
//   ① 先看是不是「留给规则的那一小撮」—— 是 ⇒ 交掌柜引擎（判定顺序即下面的顺序）：
//      1. 接上一句：引擎手里确实有上一问 / 挂着的追问 / 挂着或刚付掉的草稿卡，这一句正接着它（`Facts.continuesThread`，
//         由 `KeeperEngine.continuesThread` 照引擎自己的判据算）；
//      2. 撤销（`KeeperRules.undoCommand`）；
//      3. 收摊，而且没说今天 / 昨天 / 前天之外的日子（`KeeperRules.closeDayCommand` + `mentionsOtherDay`）；
//      4. 电力 / 额度的精确句式（整句就是「设 / 撤 / 问」那一件事：「这个月电力 1200」「咖啡额度 120」「Coffee limit 120」
//         「不要电力了」「电力还剩多少」，`isPreciseBudget`）；
//      5. 钱庄的原样问句（`isBankAsk`：整句等于 App 印出来的那几句问法 —— 钱庄答案卡的追问贴纸、聊天空页例句里的钱庄问句；用户 11-14 定，
//         先前「钱庄规则认得、不带数…」那一版留在提交 4e1ed3e6）；
//      6. 订阅的原样问句（`isSubscriptionAsk`：整句等于 App 印出来的订阅问法 —— 今天只有聊天空页例句里的「订阅到哪天」/ "My subscription"；
//         比对规矩同钱庄那一支。RULINGS H4-105（2026-11-14 晚，用户）：联网时订阅照钱庄那样收；没联网那条路不过这道闸，订阅问句照旧全由规则答。
//         先前「句里带订阅那类词 + 订阅规则认得」那一版（F8-44 / H4-100 09:5x 更正）留在提交 9f826b00）。
//   ② 不是，再看放手的条件 —— 命中任何一条 ⇒ 直接交带工具的那条路，不过规则、不过抽取（判定顺序即下面的顺序，只影响记下的理由）：
//      0. 接工具循环的上一句：工具循环这一段里还摆着它提的卡、或还在等 `ask_choice` 的回答，这一句指着一张 / 以改口开头 / 说不要了
//         （等回答时 12 个字以内的短回话也算；`followsToolThread`）—— 引擎不知道那张卡，交给它会去改最近写下的那一张；
//      1. 前几轮放手的那几种说法（`KeeperIOUPhrases.needsTools`：别人付的、AA 里我欠、点名还钱、箭头换店、I owe + 名字、问算哪天）；
//      2. 钱的方向词（`directionZH` / `directionEN`：转、红包、工资、利息、借、还、退、报销、垫、欠、收到……）；
//      3. 今天 / 昨天 / 前天之外的日子或时段（`mentionsOtherDay`）；
//      4. 两个以上的数（人数、保几年先剪掉再数，`numberCount`）；
//      5. 点了人（亲属 / 朋友 / 同事这类称呼、欠条上的名字、「跟小李」「with Tom」这类，`mentionsPerson`）；
//      6. 问句，含「教我 / 帮助」（`isQuestion`）。
//   ③ 都不是（典型：单句「商户 + 金额」，最多带今天 / 昨天 / 前天；「刚才那笔改成 23」这种简单的改）⇒ ~~照旧交掌柜引擎（规则 → 抽取）~~
//      第四轮 W14（RULINGS H4-104「只砍抽取快路」，2026-11-14）起也交工具循环，理由 `notKept`。② 那几条从此只是记录用的标签（哪一种放手），
//      走哪条路已经不看它们：① 之外（除了下面的改备注）全交工具循环。判据、词表、正则一个字没动（引擎、没联网那条路还在调其中几个）。
//      「刚才那笔备注写上 …」在 ② 之前就交引擎（`KeeperRules.noteEdit`；备注的字不拿来判放手的条件），但排在 ② 第 0 条之后
//      （工具循环手里有卡时，「那张」说的多半是那张卡）。
//      交给引擎的那几支规则没接住时，引擎在联网那一档不再问模型、直接升级（`KeeperEngine` 的 `cloudNoModel`）。
//
//  第四轮 W1b 补的两处（UNITS「W1b 的补充」第 3 条）：
//   · ② 多一条「别的币种」（`foreignCurrency`，排在「别的日子」后面）：¥ / $ / € / 人民币 / 日元 / 美元 / 欧元 / RMB / JPY / USD / EUR / 円…
//     主币种之外的 ⇒ 放手（理由 `currency`）；「块 / 元」不算（RULINGS H4-95：「块」跟主币种、「元」按人民币、都不反问 —— 「元」在引擎出草稿时改成人民币，⛔ 不为它放手）。主币种照引擎现成的取（`StreetSettings.homeCurrency`）。
//   · ② 第 5 条「点了人」：英文 for / from / with + 大写词，那个词是账上的商户名或店名时不算人（名单调用方放进 `Facts.names`）。
//  W1b 另有两处跟着改的：「还花呗」算方向词（`KeeperIOUPhrases.namedRepay` 收紧后它不再在第 1 条里放手）；问句的词表挪进 `KeeperRules`（贴纸规则共用）。
//
//  失败方向（总控 11-13）：该放手的没放手 = 规则办错账（这一轮要治的病）；不该放手的放了手 = 多等一两秒 ⇒ 拿不准的倾向放手。
//  ⚠️ 闸漏过去的句子，引擎在联网时也不让贴纸 / 进账 / 借还 / 总预算（非精确句式）这几条规则接住（`KeeperEngine.reply(scope: .cloud)`）。
//  ⛔ 没联网那条路不过这道闸（`KeeperConversation.handleOnDevice` 照旧只看 `KeeperIOUPhrases.needsTools`）。
//  ⛔ 不读库：库里的东西（钱庄的名字、在跑的固定账单）由调用方放进 `Facts`，只在要用时才取一次。
//

import Foundation

enum KeeperHandoff {

    /// 闸要的外头的事实（调用方给；单测直接填）。
    struct Facts {
        /// 引擎手里有上一问 / 挂着的追问 / 草稿卡，而这一句正接着它（`KeeperEngine.continuesThread`）。
        var continuesThread = false
        /// 工具循环这一段里还摆着它提的卡（草稿卡 / 确认小票，用户还没按）。
        var toolsHoldCard = false
        /// 工具循环还在等 `ask_choice` 的回答（贴纸上的字以外的回话也算回答它）。
        var toolsAwaitChoice = false
        /// 钱庄的名字（欠条上的人、等打款的报销、金库目标）：认「<目标名>还差多少」那句印出来的问法、认「点了人」用。
        var lexicon: @MainActor () -> KeeperBankLexicon = { KeeperBankLexicon() }
        /// 在跑的固定账单。第四轮 W14 第四件（RULINGS H4-105）之后闸不再读它（订阅只认印出来的原样问法）；这一格留着，两个调用方不用跟着改。
        var bills: @MainActor () -> [KeeperSubscriptionAsk.BillRef] = { [] }
        /// W1b：主币种（认「点了别的币种」用）。nil = 照引擎现成的取法（`StreetSettings.homeCurrency`，同 `KeeperEngine` 的 `World.home`）。
        var home: String?
        /// W1b：账上的商户名与店名（中英、规范名）—— 「Coffee from Costa 3.2」「Paid 12 for Netflix」里 for / from / with 后面那个大写词是它们时 ⛔ 不算点了人。
        /// 只在句子里真有「for / from / with + 大写词」时才取；默认空（调用方没给 = 照 W1a 的老判法）。
        var names: @MainActor () -> [String] = { [] }
        /// W1b · WIN-028 B6：引擎手里真有「刚才那笔」（`KeeperEngine.recentReceiptID != nil`）。「刚才那笔改备注」只在有的时候才留给引擎 ——
        /// 没有时引擎只会回「还没记过哪一张」，照别的句子走放手的条件（真模型那一步是先问是哪一张）。默认 false（调用方没给 = 不留）。
        var hasRecentReceipt: @MainActor () -> Bool = { false }

        init(continuesThread: Bool = false, toolsHoldCard: Bool = false, toolsAwaitChoice: Bool = false,
             lexicon: @escaping @MainActor () -> KeeperBankLexicon = { KeeperBankLexicon() },
             bills: @escaping @MainActor () -> [KeeperSubscriptionAsk.BillRef] = { [] },
             home: String? = nil,
             names: @escaping @MainActor () -> [String] = { [] },
             hasRecentReceipt: @escaping @MainActor () -> Bool = { false }) {
            self.continuesThread = continuesThread
            self.toolsHoldCard = toolsHoldCard
            self.toolsAwaitChoice = toolsAwaitChoice
            self.lexicon = lexicon
            self.bills = bills
            self.home = home
            self.names = names
            self.hasRecentReceipt = hasRecentReceipt
        }
    }

    /// 留给掌柜引擎的理由。
    enum Keep: String, Sendable {
        case thread, undo, closeDay, budget, bank, subscription
        /// 刚才那张改备注（`KeeperRules.noteEdit`）：备注里写的是自由的字（「给妈妈带的」），⛔ 不拿它判放手的条件。
        case noteEdit
        /// 哪一条放手的条件都没中（单句「商户 + 金额」这一类）。
        /// ⚠️ 第四轮 W14 起 `route` 只在空句时还给它（引擎回「说点什么」，不问模型）；改前落这里的句子现在交工具循环（`Reason.notKept`）。
        /// 留着这一档：旧的评测结果（`route.reason == "plain"`）还读得了。
        case plain
    }

    /// 放手的理由。
    enum Reason: String, Sendable {
        /// 工具循环手里有一张还摆着的卡 / 一个还在等回答的问题，这一句在说它（「那张是昨天的」「改成 35」「算了」）。
        case toolThread
        case phrase, direction, date, numbers, person, question
        /// W1b：点了主币种之外的币种（「拉面 ¥1200」「午饭 $15」「dinner 45 EUR」）—— 抽取那一跳的币种由 1.0 规则层定，¥ 读不出金额、
        /// 円 读不出币种，交给工具循环（`propose_receipt` 能带币种、也能先问）。「块 / 元」不算（RULINGS H4-95，见文件头）。
        case currency
        /// W1b · WIN-028 二：句里一个像钱的数都没有（1.0 口径 `KeeperRules.amounts`），又不在留给规则的那一小撮里 —— RULINGS H1-78 的规则只留
        /// 「单句『商户 + 金额』」，不带数的「以后 X 都记到 Y」「Show my coffee spending trend」「删掉刚才那笔」交给带工具的 Claude；
        /// 改前它们先走一次抽取（中位 1.5 秒），配 / 教那两支除了认得出的几句全是升级（对方实测 334 句里 172 句不带数）。
        case noAmount
        /// W1b · WIN-028 B2：没有上文、没指着一张、用改口的说法给一个新数（「Change Netflix to £17.99」「把咖啡改成 4.5」「改成 35」）——
        /// 引擎手里没有要改的那一张，1.0 的路由把它读成「记一笔」⇒ 新出一张开销（改前对方回放：Netflix £17.99、订阅铺）。改固定账单、改哪一张交给工具循环。
        case correction
        /// W1b · WIN-028 B4：明确的钟点（「coffee at 3pm 4.50」「下午三点」「三点半」「15:00」）—— 抽取把钟点读进了商户（「coffee at 3pm」）。
        case time
        /// W1b · WIN-028 B5：单价的说法（1.0 `LedgerSentenceRules.quotesUnitPrice`，只调不改：每斤 / 一斤 / 每升 / 每小时 / per mile / a litre / each / pp / @ …）——
        /// 引擎本来就会问「一句里有好几个数，这一张是多少？」（联网时这一问改成升级），先白等一次抽取（对方回放 23 句全是这样）。
        case unitPrice
        /// 第四轮 W14（RULINGS H4-104「只砍抽取快路」）：不在留给规则的那几支里、放手的条件也一条没中（改前「交引擎 · plain」，
        /// 走抽取 → 引擎出草稿的那一批，典型是单句「商户 + 金额」）—— 联网时不再走抽取，直接交工具循环。
        case notKept
    }

    enum Decision: Equatable, Sendable {
        case engine(Keep)
        case tools(Reason)

        var handsOff: Bool {
            if case .tools = self { return true }
            return false
        }
    }

    // MARK: - 入口

    @MainActor static func route(_ text: String, facts: Facts = Facts()) -> Decision {
        let s = normalized(text)
        guard !s.isEmpty else { return .engine(.plain) }
        // 钱庄的名字一句话最多取一次（钱庄问句、点了人两处都要）。
        var cached: KeeperBankLexicon?
        let lexicon = { () -> KeeperBankLexicon in
            if let cached { return cached }
            let made = facts.lexicon()
            cached = made
            return made
        }
        if let keep = kept(s, facts: facts, lexicon: lexicon) { return .engine(keep) }
        if followsToolThread(s, facts: facts) { return .tools(.toolThread) }
        // 刚才那张改备注是「简单的改」（UNITS W1a ③）：备注的字里有「妈妈」「转」「8 号」也不算放手的条件。
        // W1b · WIN-028 B6：引擎手里真有「刚才那笔」才留（没有就照下面放手的条件走）。
        if KeeperRules.noteEdit(s) != nil, facts.hasRecentReceipt() { return .engine(.noteEdit) }
        // 第四轮 W14（RULINGS H4-104「只砍抽取快路」）：其余的一律交工具循环。放手的条件照旧算一遍，只当记录用的标签（哪一种放手）；
        // 一条都没中的（改前「交引擎 · plain」、走抽取出草稿的那一批）理由记 `notKept`。⛔ 判据、词表、正则一个字没动，只改了这里往哪走。
        return .tools(trigger(s, people: { lexicon().people }, home: facts.home ?? StreetSettings.homeCurrency, names: facts.names) ?? .notKept)
    }

    /// 工具循环手里的那件事（还摆着的卡 / 还在等回答的 `ask_choice`），这一句在接它：指着一张（「那张」「刚才那笔」「that one」）、
    /// 以改口开头（「改成 35」「是昨天的」「换到吃饭」「make it 35」）、说不要了（「算了」「cancel」）；还在等 `ask_choice` 时，12 个字以内的短回话也算。
    /// 引擎不知道工具循环摆的卡（交给引擎，「那张是昨天的」会去改最近写下的那一张），所以交回工具循环（模型手里有那张卡）。
    static func followsToolThread(_ s: String, facts: Facts) -> Bool {
        guard facts.toolsHoldCard || facts.toolsAwaitChoice else { return false }
        if facts.toolsAwaitChoice, s.count <= 12 { return true }
        return KeeperRules.pointsAtOneReceipt(s) || KeeperRules.hit(cardFollowZH, s, caseInsensitive: false) || KeeperRules.hit(cardFollowEN, s)
    }

    /// 草稿卡挂着时，1.0 的多轮判据读成「打补丁」的一句，其实是一笔新的：带了自己的金额、又带了商户 / 店，而且没有改口的说法
    ///（「改成 / 应该是 / make it / should be …」，1.0 `AssistantAmountCorrectionRules.heads`，只读）、也没指着一张。
    /// 例：草稿卡「Tesco 12.40」挂着时说「Coffee 3.5」—— 1.0 读成把 Tesco 那张改成 £3.50、挪进咖啡铺（对方例句第 51 句）。
    /// 闸的「接上一句」、引擎的草稿补丁两处把它当新的一句（第四轮 W1b 起没联网那条路也这样，对方第 51 句）。
    static func isFreshReceipt(_ text: String, patch: AssistantDraftPatch) -> Bool {
        guard patch.amountToken != nil, patch.merchant != nil || patch.category != nil || patch.merchantNeedsModel else { return false }
        let lowered = normalized(text).lowercased()
        if AssistantAmountCorrectionRules.heads.contains(where: { lowered.contains($0.lowercased()) }) { return false }
        return !KeeperRules.pointsAtOneReceipt(text)
    }

    static let cardFollowZH = #"^\s*(?:那|这)?\s*(?:改成|改为|改到|应该是|其实是|换成|变成|换到|挪到|放到|算到|记到|是(?:在)?)|^\s*(?:算了|不要了|不记了|不用了|先不|取消|别记了?|不对)"#
    static let cardFollowEN = #"^\s*(?:make it|change it|it was|it's|it is|should be|actually|move it|put it|no,|nope|cancel|never ?mind|forget it|not that)\b"#

    /// ① 留给规则的那一小撮（顺序见文件头）。
    @MainActor static func kept(_ s: String, facts: Facts, lexicon: () -> KeeperBankLexicon) -> Keep? {
        if facts.continuesThread { return .thread }
        if KeeperRules.undoCommand(s) { return .undo }
        if KeeperRules.closeDayCommand(s) != nil, !mentionsOtherDay(s) { return .closeDay }
        if isPreciseBudget(s) { return .budget }
        // 钱庄照 RULINGS H4-100：整句等于 App 印出来的那一句才留，别的钱庄问句全交工具循环。
        if isBankAsk(s, lexicon: lexicon) { return .bank }
        // 订阅照 RULINGS H4-105（同钱庄 H4-100）：整句等于 App 印出来的订阅问法才留，别的订阅问句（「怎么取消订阅」「我有个优惠码」
        // 「把 Netflix 的订阅取消」…）联网时交工具循环。⛔ 订阅规则本身（认什么、答什么）一个字没动；没联网那条路不过这道闸，照旧全由规则答。
        if isSubscriptionAsk(s) { return .subscription }
        return nil
    }

    /// ② 放手的条件（顺序见文件头；W1b 在「别的日子」后面插了「别的币种」）。
    /// `home`：主币种；`names`：账上的商户 / 店名（只在「for / from / with + 大写词」时才取）。
    @MainActor static func trigger(_ s: String, people: () -> [String] = { [] }, home: String = "GBP",
                                   names: @MainActor () -> [String] = { [] }) -> Reason? {
        if KeeperIOUPhrases.needsTools(s) { return .phrase }
        if mentionsDirection(s) { return .direction }
        if mentionsOtherDay(s) { return .date }
        if mentionsClockTime(s) { return .time }
        if foreignCurrency(s, home: home) != nil { return .currency }
        if numberCount(s) >= 2 { return .numbers }
        if LedgerSentenceRules.quotesUnitPrice(s) || mentionsMultiplier(s) { return .unitPrice }
        if correctsAnAmountWithoutPointing(s) { return .correction }
        if mentionsPerson(s, people: people(), names: names) { return .person }
        if isQuestion(s) { return .question }
        // WIN-028 · 二：一个像钱的数都没有（人数、保几年剪掉之后；1.0 口径，写成字的「二十块」「five pounds」「a tenner」它数得到，
        // 「三十五」「五十」「fifteen」这种不带单位的数它数不到 —— 那几种从此也交工具循环，W1b-NOTES 第 14 节有量出来的表）。
        if numberCount(s) == 0 { return .noAmount }
        return nil
    }

    // MARK: - ② 别的币种（W1b · UNITS「W1b 的补充」第 3 条 ①）

    /// 句子里点了主币种之外的币种 ⇒ 那一支（裸 ¥ / ￥ 分不清日元人民币时回 "¥"）；没有 = nil。
    /// 判据只调 1.0 现成的（只调不改）：`LedgerSentenceRules.currencyPrior`（符号、码、中英说法；「块 / 元」贴着数时它当主币种，所以这两个字天然不算）、
    /// `bareYenReading`（裸 ¥ / ￥：主币种是人民币 / 日元时它不算外币）；外加 1.0 表里没有的「円」（贴着数）。
    static func foreignCurrency(_ s: String, home: String) -> String? {
        let h = home.uppercased()
        if let said = LedgerSentenceRules.currencyPrior(s, from: LedgerSentenceRules.detectableCurrencies([h])), said.uppercased() != h {
            return said.uppercased()
        }
        if let yen = LedgerSentenceRules.bareYenReading(s, home: h) { return yen.code ?? "¥" }
        if KeeperRules.saysYenKanji(s), h != "JPY" { return "JPY" }
        return nil
    }

    static func normalized(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "‘", with: "'")
    }

    // MARK: - ① 电力 / 额度的精确句式

    /// 金额：可带币种符号、千分位、小数、k / 千 / 万，后面可跟「块 / 元 / 镑」这类单位。
    static let amount = #"(?:[£$€¥￥]\s*)?\d[\d,]*(?:\.\d+)?\s*(?:k|K|千|万)?\s*(?:块钱|块|元|镑|英镑|pounds?|quid|bucks)?"#
    static let zhTail = #"\s*(?:吧|啊|呀)?\s*[。！!.]?$"#
    static let enTail = #"(?:\s+please)?\s*[.!]?$"#
    static let zhSetVerb = #"(?:就|先)?\s*(?:改成|改为|改到|设成|设为|设到|定成|定为|定在|调成|调到|调为|是|为|设|定|改|给)?"#
    /// 句首可带的期别（「这个月」「本月」「每月」）。
    static let zhPeriodHead = #"(?:这个月|本月|这期|本期|每个月|每月)?\s*(?:的)?"#
    /// 店名那一格（「咖啡」「咖啡铺」「这家店」；拉丁字母的店名一到两个词）。⚠️ 只看形状，店在不在由引擎去库里认。
    static let zhShop = #"(?:这家店|这家|这个店|这铺|那家|[\p{Han}A-Za-z'&\-]{1,12}?)?\s*(?:的|铺|店|铺的|店的)?"#
    static let enShop = #"(?:[A-Za-z'&\-]+(?:\s+[A-Za-z'&\-]+)?\s+)?"#

    static let precisePatterns: [String] = [
        // 电力 · 设：「这个月电力 1200」「电力改成 1500」「预算 100」「每月预算 3000」
        #"^(?:把|将)?\s*"# + zhPeriodHead + #"(?:总)?(?:电力|预算)\s*"# + zhSetVerb + #"\s*"# + amount + zhTail,
        // 电力 · 设（英）："power 1200 this month" "set the budget to 1500" "monthly budget 3000"
        #"(?i)^(?:please\s+)?(?:(?:set|change|make|put)\s+)?(?:the\s+|my\s+)?(?:this\s+month's\s+|monthly\s+|total\s+)?(?:power|budget)(?:\s+(?:for\s+)?this\s+month)?\s*(?:to|at|=|is|of)?\s*"# + amount + #"(?:\s+(?:for\s+)?(?:this|a|per)\s+month)?"# + enTail,
        // 电力 · 撤：「不要电力了」「电力不要了」「取消这个月的预算」
        #"^(?:把|将)?\s*"# + zhPeriodHead + #"(?:总)?(?:电力|预算)\s*(?:就|先|也)?\s*(?:不要了?|取消(?:掉)?|关掉|撤掉|去掉|停掉|不用了?|不设了?|删掉|删了|撤了)(?:了)?"# + zhTail,
        #"^(?:不要|取消|关掉|撤掉|去掉|停掉|不用|不设|删掉)(?:了)?\s*"# + zhPeriodHead + #"(?:总)?(?:电力|预算)(?:了)?"# + zhTail,
        // 电力 · 撤（英）
        #"(?i)^(?:please\s+)?(?:remove|cancel|turn off|drop|clear|delete|stop|get rid of|no more)\s+(?:the\s+|my\s+|this\s+month's\s+|monthly\s+)*(?:power|budget)"# + enTail,
        #"(?i)^(?:(?:power|budget)\s+off|no\s+(?:more\s+)?(?:power|budget))"# + enTail,
        // 电力 · 问：「电力还剩多少」「预算还有多少」「电力情况」
        #"^"# + zhPeriodHead + #"(?:总)?(?:电力|预算)\s*(?:还)?\s*(?:剩下|剩多少|剩|还有多少|有多少|多少|情况|状态|怎么样)(?:了)?\s*(?:吗|呢)?\s*[？?。]?$"#,
        // 电力 · 问（英）："power left?" "how much budget is left?" "budget status"
        #"(?i)^(?:how\s+much\s+)?(?:my\s+|the\s+)?(?:power|budget)\s+(?:is\s+|do\s+i\s+have\s+)?(?:left|remaining|status)\s*\??$"#,
        #"(?i)^how\s+much\s+(?:power|budget)\s+(?:is\s+|do\s+i\s+have\s+)?(?:left|remaining)\s*\??$"#,
        // 额度 · 设：「咖啡额度 120」「额度改成 £150」「这家店额度改成 150」「给咖啡定个额度 120」
        #"^(?:把|将|给)?\s*"# + zhShop + #"\s*(?:每个月|每月|这个月)?\s*(?:的)?\s*(?:定个|设个|加个)?(?:额度|限额)\s*"# + zhSetVerb + #"\s*"# + amount + zhTail,
        // 额度 · 设（英）："Coffee limit 120" "Set limit to £150" "set the coffee limit to 120" "limit for Coffee 120"
        #"(?i)^(?:please\s+)?(?:(?:set|change|make|put)\s+)?(?:the\s+|a\s+|my\s+)?"# + enShop + #"(?:shop\s+)?limit(?:\s+(?:for|on)\s+[A-Za-z'&\-]+(?:\s+[A-Za-z'&\-]+)?)?\s*(?:to|at|=|of)?\s*"# + amount + #"(?:\s+(?:a|per)\s+month)?"# + enTail,
        // 额度 · 撤：「咖啡额度不要了」「取消咖啡的额度」
        #"^(?:把|将)?\s*"# + zhShop + #"\s*(?:额度|限额)\s*(?:就|先|也)?\s*(?:不要了?|取消(?:掉)?|去掉|撤掉|删掉|不定了?|不设了?)(?:了)?"# + zhTail,
        #"^(?:不要|取消|去掉|撤掉|删掉|不定|不设)(?:了)?\s*"# + zhShop + #"\s*(?:额度|限额)(?:了)?"# + zhTail,
        // 额度 · 撤（英）
        #"(?i)^(?:please\s+)?(?:remove|cancel|drop|clear|delete)\s+(?:the\s+|this\s+|that\s+|my\s+)?"# + enShop + #"(?:shop\s+)?limit(?:\s+(?:for|on)\s+[A-Za-z'&\-]+(?:\s+[A-Za-z'&\-]+)?)?"# + enTail,
        #"(?i)^no\s+(?:more\s+)?limit(?:\s+(?:for|on)\s+[A-Za-z'&\-]+(?:\s+[A-Za-z'&\-]+)?)?"# + enTail,
    ]

    /// 整句就是电力 / 额度的「设 / 撤 / 问」那一件事（RULINGS H1-78「这个月电力 1200」「咖啡额度 120」这类精确句式）。
    /// 引擎在联网时也拿它判电力那三条规则接不接（`KeeperEngine.v7Reply`）。
    static func isPreciseBudget(_ text: String) -> Bool {
        let s = normalized(text)
        guard !s.isEmpty, s.count <= 40 else { return false }
        return precisePatterns.contains { KeeperRules.hit($0, s, caseInsensitive: false) }
    }

    // MARK: - ① 钱庄的原样问句（RULINGS H4-100：整句等于 App 印出来的那一句才算）· 订阅的问句（F8-44，不变）
    //
    // 钱庄：H1-78「原样的钱庄问句」字面最紧的读法（对方评测会话把两种做法摆给用户，用户选的这一种；H4-100）：
    // 联网时规则只留 App 自己印给人点的那几句问法，整句对上才算 —— 多一个字少一个字都不算，⛔ 不再看句里有没有欠 / 存 / 工资这些词，
    // 也没有「怎么 / 为什么」「问的是数还是人」这些排除条件和例外表。别的钱庄问句全交工具循环。没联网那条路不过这道闸，照旧。
    // 先前那一版（按句式分、逐句判 45 句，「只留问数 / 人 / 时间、而且答得到点上的」）留在提交 4e1ed3e6。
    // 订阅：RULINGS H4-105（第四轮 W14 第四件）起同钱庄 —— 整句等于 App 印出来的订阅问法才留（`isSubscriptionAsk`）。
    // 先前「`mentionsSubscription` + `KeeperSubscriptionRules.ask`」那一版（F8-44，H4-100 09:5x 更正）留在提交 9f826b00。

    static let printedLangs = ["zh-Hans", "en"]

    /// 比对用的样子：统一撇号（`normalized`）、去掉首尾空白和句末标点（？?。.!！，连着几个也去）、不计大小写。中间的字一个都不动。
    static func printedKey(_ text: String) -> String {
        var t = normalized(text)
        while let last = t.last, last.isWhitespace || "？?。.!！".contains(last) { t.removeLast() }
        return t.lowercased()
    }

    /// App 印给人点的钱庄问法里不随账变的那几句（中英两种都算；字一律从印它的那一处取，App 改了字这里跟着变）：
    /// · 钱庄答案卡下面的追问贴纸（`KeeperBankCopy`，只读）：谁还欠我钱 / 我欠谁 / 还有多少没报 / 金库有多少 / 这个月进账多少；
    /// · 聊天空页的例句（稿图 90，`KeeperFormat.exampleRows`）里是钱庄问句的那几句（`bankExamples`：谁还欠我钱 / 我还欠谁钱）。
    /// 不在这里的：「<目标名>还差多少」要看账上的目标（`printedBankAsks(goals:)`）；记还款的贴纸（`chipGotBack` / `chipRepay`「阿明还了我 24」
    /// 「还了小王 300」、欠条卡的「还清小王 £300」）带数、不是问句；钱庄答案下面的「上个月呢 / 这个月呢」是接上一句（`Facts.continuesThread`）。
    static func printedBankAsksWithoutGoals() -> [String] {
        printedLangs.flatMap { lang in
            [KeeperBankCopy.chipWhoOwesMe(lang), KeeperBankCopy.chipWhoDoIOwe(lang), KeeperBankCopy.chipClaims(lang),
             KeeperBankCopy.chipVault(lang), KeeperBankCopy.chipIncome(lang)] + bankExamples(lang)
        }
    }

    /// 全部印出来的钱庄问法：上面那几句 +「<目标名>还差多少」/ "<goal>: how much left?"（`KeeperBankCopy.chipGoalLeft`，目标名 = 账上真有的）。
    static func printedBankAsks(goals: [String]) -> [String] {
        printedBankAsksWithoutGoals() + goals.flatMap { goal in printedLangs.map { KeeperBankCopy.chipGoalLeft(goal, $0) } }
    }

    /// 例句里挑钱庄问句：不带数、钱庄规则认得的那几句。「这个月咖啡喝了多少」「上个月的月结单」钱庄规则不认，「先还小王 100」「AA，小李付的，我欠他 24」带数 ——
    /// 都不算（`W1bPrintedAsksTests` 钉着挑出来的就是「谁还欠我钱 / 我还欠谁钱」「Who owes me / Who do I owe」）。
    static func bankExamples(_ lang: String) -> [String] {
        KeeperFormat.exampleRows(lang: lang).flatMap(\.items).filter {
            KeeperRules.amounts($0).isEmpty && KeeperBankRules.parse($0, lexicon: { KeeperBankLexicon() }) != nil
        }
    }

    /// 钱庄的原样问句：整句（`printedKey` 之后）等于印出来的某一句。目标名只在句尾对得上「还差多少 / : how much left」那半截时才去读账。
    static func isBankAsk(_ s: String, lexicon: () -> KeeperBankLexicon) -> Bool {
        let key = printedKey(s)
        guard !key.isEmpty else { return false }
        if printedBankAsksWithoutGoals().contains(where: { printedKey($0) == key }) { return true }
        let tails = printedLangs.map { printedKey(KeeperBankCopy.chipGoalLeft("", $0)) }.filter { !$0.isEmpty }
        guard tails.contains(where: { key.hasSuffix($0) && key.count > $0.count }) else { return false }
        return printedBankAsks(goals: lexicon().goals).contains { printedKey($0) == key }
    }

    /// App 印给人点的订阅问法（中英两种都算；字一律从印它的那一处取，App 改了字这里跟着变）：
    /// · 聊天空页的例句（稿图 90，`KeeperFormat.exampleRows`）里订阅规则认得的那几句（今天是「订阅到哪天」/ "My subscription"，`W14SubscriptionAskTests` 钉着）。
    /// 不在这里的（读代码核过，W14-NOTES 第 10 节逐处列了）：订阅规则的答句只带去处条、不摆问法贴纸；订阅页 / 设置 › 订阅 / 帮助里没有给人点了发给掌柜的问法；
    /// 稿图 112 那一屏（`MockupSUBB.prepareChat`）里「用户说的」三句是稿图上的对话，不是印给人点的问法。
    static func subscriptionExamples(_ lang: String) -> [String] {
        KeeperFormat.exampleRows(lang: lang).flatMap(\.items).filter { KeeperSubscriptionRules.ask($0) != nil }
    }

    /// 订阅的原样问句：整句（`printedKey` 之后：去首尾空白与句末标点、不计大小写）等于印出来的某一句。
    static func isSubscriptionAsk(_ s: String) -> Bool {
        let key = printedKey(s)
        guard !key.isEmpty else { return false }
        return printedLangs.flatMap(subscriptionExamples).contains { printedKey($0) == key }
    }

    /// 句里带订阅那类词（订阅 / subscri… / 优惠码 / promo code…）。第四轮 W14 第四件（RULINGS H4-105）起闸不再用它判订阅（只认印出来的原样问法）；
    /// 判据一个字没动，留着（W1a 起的判法，F8-44）。
    static func mentionsSubscription(_ s: String) -> Bool {
        KeeperRules.hit(#"订阅|\bsubscri\w*|\bunsubscribe\b|优惠码|兑换码|促销码|折扣码|\bpromo\s*code\b|\boffer\s*code\b|\bcoupon\b|\bredeem\b"#, s)
    }

    // MARK: - ② 钱的方向词

    /// 中文。「还 / 转 / 借 / 退 / 垫 / 收了」挨着的几种常见词不算（「还有」「还是」「转角」「借记卡」「退休」「鼠标垫」「补收了」）。
    static let directionZH = #"还(?=花呗)|(?<![旋扭逆空打周])转(?![角弯发告身头向换变播载眼盘椅悠圈动机])|红包|工资|薪水|薪资|发薪|月薪|奖金|年终奖|利息|分红|借(?!记|口|鉴|助)|还(?!是|有|要|没|在|行|好|会|能|可|得|剩|差|挺|算|真|蛮|不|很|更|再|又|也|早|晚|以为|记得|买|吃|喝|打|去|坐|点|叫|花|加|拿|带|看|玩)|退(?!休|出|伍|学|役|化|步|缩|让|场)|报销|(?<![鼠坐床脚靠鞋腰护椅枕膝伽])垫(?![子片圈板布肩])|欠|收到|收回|(?<!补)收了|收款|到账|进账|入账|回款|打款|汇款|存钱|存款|存了|存入|存进|存到|取出|取了|取钱|卖了|卖掉|卖出|二手卖|赚|挣|收入|零花钱|压岁钱|生活费|份子钱|礼金|随礼|押金|定金|订金|返现|返利|赔偿|赔了|充值|提现"#
    /// 英文。
    static let directionEN = #"\b(?:transfer(?:red|ring|s)?|sent|send|sending|wired?|e-?transfer|salary|wages?|pay ?checks?|pay ?cheques?|pay ?day|bonus|interest|dividends?|borrow(?:ed|ing|s)?|lent|lend(?:ing|s)?|loan(?:ed|s)?|owe[sd]?|owing|debts?|refund(?:ed|s)?|reimburs\w*|claim(?:ed|s)?|expensed|received?|deposit(?:ed|s)?|withdr[ae]w\w*|sold|sell(?:ing)?|earn(?:ed|ings|t)?|income|allowance|pocket money|cash ?back|top(?:ped)?[- ]?ups?|repa(?:y|id|ying)|settled? up)\b|\breturn(?:ed|ing|s)?\b(?!\s+(?:ticket|trip|journey|fare|flight))|\b(?:paid|pay|gave|give|got|get|getting)\s+(?:[\w'£$€¥.,]+\s+){0,3}back\b|\bgot paid\b|\bpaid me\b|\bpay me\b"#

    static func mentionsDirection(_ text: String) -> Bool {
        let s = normalized(text)
        return KeeperRules.hit(directionZH, s, caseInsensitive: false) || KeeperRules.hit(directionEN, s) || movesVaultMoney(s)
            || saysMoneyCameIn(s)
    }

    /// W1b · WIN-034（总控 11-14 跟进二第三条）：进账明摆着的几种说法 —— 对方 102 句（抽取读成记一笔、真模型也记一笔）里 15 句是进账，
    /// 漏在这里：「I was paid £300 for the gig」「we were paid £600」「I've just been paid」「£450 in from the client」「the client's payment of 220 came in」
    /// 「客户那边 3200 刚打过来」「租客的房租到了 2600」「客户付了我 3000 的尾款」。只补这几种明摆着的（⛔ 不为追全堆词：钱在句子里算哪一类，
    /// 总控在和对方商量让抽取那一跳多答一格，不在这一批）。反例（不算）：「I paid 30」「paid the plumber's invoice 180」「dinner came in at £45」
    /// 「跟客户吃饭付了 300」「打车过来 30」「外卖到了 30」。⚠️ 「I was paid, so I splurged £200 on shoes」这类（钱是后半句那笔开销）也会放手 —— 交给模型判。
    static let moneyCameInZH = #"打过来|打给我|打到我|付了我|付给我|给我付了|给我打了|(?:房租|租金|尾款|货款|稿费|款项|款)\s*(?:已经|刚刚|刚|也)?\s*到了"#
    static let moneyCameInEN = #"\b(?:was|were|been|being|get|gets|getting|gotten)\s+paid\b|\bcame\s+in\b(?!\s+(?:at|under|over|around|about|handy|useful|first|second|third|last|to|for|with|on|cheaper|higher|lower)\b)|[£$€]?\d[\d.,]*\s*(?:k|quid|pounds?|bucks|dollars?|euros?)?\s+in\s+from\b|\b(?:rent|payment|invoice)\b[^.!?]{0,30}?\b(?:arrived|came through|cleared|landed)\b"#

    static func saysMoneyCameIn(_ text: String) -> Bool {
        let s = normalized(text)
        return KeeperRules.hit(moneyCameInZH, s, caseInsensitive: false) || KeeperRules.hit(moneyCameInEN, s)
    }

    // MARK: WIN-028 · 三：往金库存 / 从金库取

    /// 「往旅行基金存 200」「存 200」「从金库取 100 出来」「取 100」：钱进出金库（方向词表里有「存钱 / 存了 / 存入 / 取出 / 取了」，
    /// 没有「存 / 取 + 数」「往 … 存」「从 … 取」）。⛔ 「存包 5 块」「寄存 5 块」「取快递」不算（「存 / 取」后面不是数、「往 / 从」后面不是存钱的地方）。
    static let vaultMoveZH = #"(?<!寄)存(?![包车放档盘])\s*(?:了)?\s*[£$€¥￥]?\s*\d|取\s*(?:了|出)?\s*[£$€¥￥]?\s*\d|往[^，,。！？?!]{0,10}?(?:金库|存钱罐|基金|储蓄|目标|账户|卡里|余额|零钱)[^，,。！？?!]{0,4}?存|从[^，,。！？?!]{0,10}?(?:金库|存钱罐|基金|储蓄|目标|账户|卡里|余额|零钱)[^，,。！？?!]{0,4}?取"#
    /// "Put £50 into my emergency fund" "Take £200 out of my holiday fund"：⛔ "put petrol in the car 40" "take the bus 2.80" 不算（后面不是存钱的地方）。
    static let vaultMoveEN = #"\b(?:put|add|move|pay)\b[^.!?]{0,30}?\b(?:into|in|to)\b[^.!?]{0,25}?\b(?:fund|funds|savings|vault|goal|pot|jar|piggy ?bank|isa)\b|\b(?:take|took|taking)\b[^.!?]{0,30}?\bout of\b[^.!?]{0,25}?\b(?:fund|funds|savings|vault|goal|pot|jar|piggy ?bank|isa|account)\b"#

    static func movesVaultMoney(_ text: String) -> Bool {
        let s = normalized(text)
        return KeeperRules.hit(vaultMoveZH, s, caseInsensitive: false) || KeeperRules.hit(vaultMoveEN, s)
    }

    // MARK: - ② 今天 / 昨天 / 前天之外的日子或时段

    /// 允许的那几个：今天 / 昨天 / 前天及其说法、一天里的钟点段（不换日子）。剪掉之后再看剩下的。
    static let allowedDays = #"今天|今日|今早|今晚|今儿|昨天|昨日|昨晚|昨儿|(?<!大)前天|前晚|刚才|刚刚|早上|上午|中午|下午|傍晚|晚上|夜里|\btoday\b|\btonight\b|\bthis\s+(?:morning|afternoon|evening)\b|\byesterday\b|\blast\s+night\b|\bthe\s+day\s+before\s+yesterday\b|\bjust\s+now\b|\bat\s+(?:lunch|noon|breakfast|dinner)\b"#

    /// 自己的词表（1.0 的几张表之外的兜底，中英）。
    static let otherDayZH = #"明天|后天|大后天|大前天|下周|下个?星期|下礼拜|下个月|下月|明年|月初|月中|月底|月末|年初|年底|年末|周末|这周|本周|上周|上个?星期|上礼拜|这个?星期|周[一二三四五六日天]|星期[一二三四五六日天]|礼拜[一二三四五六日天]|\d{1,2}\s*[号](?!码|线|楼|房|店)|\d{1,2}\s*日(?!元|币|式|料)|[一二三四五六七八九十]{1,3}号(?!码|线|楼|房|店)|\d{1,2}\s*月(?!饼)|(?:十[一二]?|[一二三四五六七八九])月(?![饼子光亮球票卡租供薪费嫂度均])|上个月|上月|这个月|本月|今年|去年|前年|这期|本期|上期|最近|近\s*\d+\s*天|这几天|那几天|前几天|那天|每天|每周|每个?月|每年|天天|以来|至今|到现在|期间|第二天|第二日|隔天|次日|翌日|前一天|头一天"#
    static let otherDayEN = #"\b(?:tomorrow|ago|recently|lately|since|daily|weekly|yearly|annual(?:ly)?|weekend|fortnight)\b|\bthe\s+(?:day|night|morning|evening)\s+(?:after|before)\b|\b(?:the\s+)?(?:next|following|previous)\s+(?:day|morning|night|evening)\b|\b(?:next|last|this|previous)\s+(?:week|month|year|period|weekend|monday|tuesday|wednesday|thursday|friday|saturday|sunday)\b|\bon\s+the\s+\d{1,2}(?:st|nd|rd|th)?\b|\b\d{1,2}(?:st|nd|rd|th)\b|\b(?:monday|tuesday|wednesday|thursday|friday|saturday|sunday)s?\b|\b(?:mon|tue|tues|wed|weds|thu|thur|thurs|fri|sat|sun)\b|\b(?:january|february|march|april|june|july|august|september|october|november|december)\b|\b(?:jan|feb|mar|apr|may|jun|jul|aug|sep|sept|oct|nov|dec)\.?\s+\d{1,2}\b|\b\d{1,2}\s+(?:jan|feb|mar|apr|may|jun|jul|aug|sep|sept|oct|nov|dec)\b|\b(?:in|on|during)\s+may\b|\bso\s+far\b|\b(?:per|a|every)\s+(?:day|week|month|year)\b|\b\d{4}-\d{1,2}-\d{1,2}\b|\b\d{1,2}/\d{1,2}(?:/\d{2,4})?\b"#

    /// W1b · WIN-028 B3：相对说法的日子（「the day after」「the next day」「第二天」「隔天」「次日」「前一天」「头一天」）——
    /// 1.0 读不出（记成今天，商户成了「Lunch the day after」）。闸照「别的日子」放手（上面两张表里补了这几个）；没联网时引擎回「要联网」（`KeeperEngine.logReply`）。
    static let relativeDayPattern = #"第二天|第二日|隔天|次日|翌日|前一天|头一天|\bthe\s+(?:day|night|morning|evening)\s+(?:after|before)\b|\b(?:the\s+)?(?:next|following|previous)\s+(?:day|morning|night|evening)\b"#

    static func mentionsRelativeDay(_ text: String) -> Bool {
        let rest = KeeperRules.replacing(allowedDays, in: normalized(text), with: " ")
        return KeeperRules.hit(relativeDayPattern, rest)
    }

    // MARK: WIN-028 · B4：明确的钟点

    /// 「3pm」「3:30pm」「15:00」「下午三点」「三点半」「8点」：⛔ 「12.30」（点号）可能是钱、「一点儿」「差一点」「点了杯咖啡」不是钟点。
    static let clockTimeZH = #"(?:上午|下午|晚上|早上|中午|凌晨|傍晚|今早|今晚|昨晚)\s*(?:\d{1,2}|[一二两三四五六七八九十]{1,3})\s*点|(?:\d{1,2}|[一二两三四五六七八九十]{1,3})\s*点\s*(?:半|钟|过|[0-9一二三四五六七八九十]{1,3}\s*分)|(?<![\d.])\d{1,2}\s*点(?![儿心数评子赞头])"#
    static let clockTimeEN = #"\b\d{1,2}(?::[0-5]\d)?\s*(?:am|pm|a\.m\.|p\.m\.)(?![a-z])|\b(?:[01]?\d|2[0-3]):[0-5]\d\b"#

    static func mentionsClockTime(_ text: String) -> Bool {
        let s = normalized(text)
        return KeeperRules.hit(clockTimeZH, s, caseInsensitive: false) || KeeperRules.hit(clockTimeEN, s)
    }

    // MARK: WIN-028 · B5 / WIN-034：单价的说法

    /// 单价的说法大都由 1.0 的 `LedgerSentenceRules.quotesUnitPrice` 认（只调不改；对方 102 句里的「x3」「/晚」「/杯」「/head」「/night」
    /// 「15 一杯」「10 块一小时」「一晚 400」「60 一公斤」「3 块一个」「单价」「ea」「a go」「a game」「a night」「per diem」「4 pints at £5.20」
    /// Mac 上量过它都认得，W1b-NOTES 第 14 节有表）。它不认的只有乘号在价钱前面的件数：「瑜伽课 ×2 300 块」「x3 coffee 9」「coffee 3 x 2」。
    /// ⛔ 「Xbox 30」「tax 3」「max 5」（x 前面是字母）不算。
    static let multiplierCount = #"(?<![A-Za-z])[x×]\s?\d|\d\s?[x×](?![A-Za-z])"#

    static func mentionsMultiplier(_ text: String) -> Bool {
        KeeperRules.hit(multiplierCount, normalized(text))
    }

    // MARK: WIN-028 · B2：改口给一个新数，手里却没有要改的那一张

    /// 改口的说法 + 紧跟着一个新数：「Change Netflix to £17.99」「Update Spotify to 11.99」「make it 35」「把咖啡改成 4.5」「改成 35」。
    /// ⛔ 「change oil 40」「fix my bike 30」不算（没有「to + 数」的改口形状）；电力 / 额度的说法不算（精确句式那一条认，见 `isPreciseBudget`）。
    static let correctionEN = #"^\s*(?:please\s+)?(?:change|update|set|correct|adjust|amend|switch)\b[^.!?]{0,40}?\b(?:to|into|as)\s*[£$€¥￥]?\s*\d|^\s*(?:please\s+)?make\s+(?:it|that|this)\s+[£$€¥￥]?\s*\d"#
    static let correctionZH = #"(?:改成|改为|改到|调成|调到|调为|换成|设成|设为|定成|更正为|更新为)\s*[£$€¥￥]?\s*\d"#

    /// 没指着一张（「刚才那笔改成 23」指着一张，照旧交引擎改它）、带数、又是改口的说法 ⇒ 引擎手里没有要改的那一张（接上一句的在前面就留给引擎了）。
    static func correctsAnAmountWithoutPointing(_ text: String) -> Bool {
        let s = normalized(text)
        guard KeeperRules.hit(correctionZH, s, caseInsensitive: false) || KeeperRules.hit(correctionEN, s) else { return false }
        guard !KeeperRules.pointsAtOneReceipt(s), numberCount(s) >= 1 else { return false }
        return !KeeperRules.hit(KeeperRules.powerPattern, s) && !KeeperRules.hit(KeeperRules.limitPattern, s)
    }

    /// 句子里有没有今天 / 昨天 / 前天之外的日子或时段（RULINGS H1-78「带日期的」）。
    static func mentionsOtherDay(_ text: String) -> Bool {
        let rest = KeeperRules.replacing(allowedDays, in: normalized(text), with: " ")
        if KeeperRules.hit(otherDayZH, rest, caseInsensitive: false) || KeeperRules.hit(otherDayEN, rest) { return true }
        // 1.0 的几张表（全 App 唯一一份时段 / 日子判据，只调不改）：问账的时段表、「读不出的时段」、记账读出来的周几 / N 天前、未来 / 绝对日期。
        if let period = LedgerQueryRules.periodPrior(rest), period != .today, period != .yesterday { return true }
        if LedgerQueryRules.mentionsUnsupportedPeriod(rest) { return true }
        if LedgerSentenceRules.dayPrior(rest).said { return true }
        switch LedgerSentenceRules.refusal(for: rest) {
        case .futureDate?, .unsupportedDate?: return true
        default: return false
        }
    }

    // MARK: - ② 两个以上的数

    /// 保几年（「保两年」「2 year warranty」）那一截不是钱，数之前剪掉；人数（「四个人」「split four ways」）同理。
    static let warrantyYears = #"保(?:修)?\s*(?:[0-9]{1,2}|[一二两三四五六七八九十])\s*年|\b(?:[0-9]{1,2}|one|two|three|four|five|six|seven|eight|nine|ten)[- ]years?\s+(?:warranty|guarantee)\b|\b(?:warranty|guarantee|guaranteed)\s+(?:for\s+)?(?:[0-9]{1,2}|one|two|three|four|five|six|seven|eight|nine|ten)\s+years?\b"#

    /// 像钱的数有几个（1.0 口径，`KeeperRules.amounts`）。
    static func numberCount(_ text: String) -> Int {
        let s = KeeperRules.replacing(warrantyYears, in: KeeperRules.strippingPeopleCount(normalized(text)), with: " ")
        return KeeperRules.amounts(s).count
    }

    // MARK: - ② 点了人

    static let kinZH = #"妈妈|爸爸|老妈|老爸|我妈|我爸|爸妈|父母|母亲|父亲|弟弟|妹妹|哥哥|姐姐|老婆|老公|媳妇|丈夫|妻子|女朋友|男朋友|女友|男友|对象|儿子|女儿|孩子|宝宝|爷爷|奶奶|外公|外婆|姥姥|姥爷|阿姨|叔叔|舅舅|舅妈|姑姑|姨妈|婶婶|伯伯|表哥|表姐|表弟|表妹|堂哥|堂姐|堂弟|堂妹|亲戚|朋友|同事|同学|室友|舍友|邻居|房东|闺蜜"#
    static let kinEN = #"\b(?:mum|mom|mother|dad|father|parents|brother|sister|bro|sis|wife|husband|girlfriend|boyfriend|partner|son|daughter|kids?|child|children|grandma|grandpa|granny|grandmother|grandfather|aunt|auntie|uncle|cousin|nephew|niece|friends?|mates?|colleagues?|co-?workers?|flatmates?|roommates?|housemates?|neighbou?rs?|landlord|landlady)\b"#
    /// 「跟 / 和 / 给 / 帮 / 替 / 请 / 陪 / 找 / 问 / 向」+ 小X / 老X / 阿X（后面那个字不是小票、小时、老家这类词的那半）；「小李请 / 小李帮我 / 小李给我」。
    static let nameZH = #"(?:跟|和|同|给|帮|替|请|陪|找|问|向|管|欠)\s*(?:小|老|阿)(?![票时费吃区店卖菜龙笼家板师式款样子姨公婆])[\p{Han}]|(?:^|[，,\s])(?:小|老|阿)(?![票时费吃区店卖菜龙笼家板师式款样子姨公婆])[\p{Han}]{1,2}?(?:请|帮我|替我|给我|跟我|和我|陪我)"#
    /// 英文：with / from / for / owe / lent … 后面紧跟一个大写开头的词（不是代词、不是一顿饭）。
    static let nameEN = #"\b(?i:with|from|for|owe|owes|owed|lent|lend|borrowed|treated|treat|paid|gave|sent|told)\s+(?!(?i:the|a|an|my|me|you|him|her|them|us|it|this|that|these|those|work|lunch|dinner|breakfast|coffee|tea|food|groceries|rent|tax|later|now|today|yesterday|myself|everyone|everybody|all|both|two|three|four|i)\b)[A-Z][a-z]+"#

    /// W1b（UNITS「W1b 的补充」第 3 条 ②）：英文「for / from / with + 大写词」那个词是账上的商户名或店名时 ⛔ 不算点了人
    /// （「Coffee from Costa 3.2」「Paid 12 for Netflix」改前白白放手）。名单只在真有这种形状时才取（`names`，调用方给，闸不读库）。
    @MainActor static func mentionsPerson(_ text: String, people: [String] = [], names: @MainActor () -> [String] = { [] }) -> Bool {
        let s = normalized(text)
        if KeeperRules.hit(kinZH, s, caseInsensitive: false) || KeeperRules.hit(kinEN, s) { return true }
        if KeeperRules.hit(nameZH, s, caseInsensitive: false) { return true }
        if namesAPersonInEnglish(s, names: names) { return true }
        return KeeperBankRules.longestMention(of: people, in: s) != nil
    }

    /// `nameEN` 的每一处命中：for / from / with 后面那个大写词是账上的商户 / 店（整词、不分大小写，或是某个名字的第一个词）⇒ 这一处不算人。
    @MainActor static func namesAPersonInEnglish(_ s: String, names: @MainActor () -> [String]) -> Bool {
        guard let regex = try? NSRegularExpression(pattern: nameEN) else { return false }
        let ns = s as NSString
        let hits = regex.matches(in: s, range: NSRange(location: 0, length: ns.length))
        guard !hits.isEmpty else { return false }
        var known: Set<String>?
        for m in hits {
            let matched = ns.substring(with: m.range)
            let parts = matched.split(separator: " ", omittingEmptySubsequences: true)
            guard let verb = parts.first?.lowercased(), let word = parts.last.map(String.init) else { return true }
            guard ["for", "from", "with"].contains(verb) else { return true }
            if known == nil {
                known = Set(names().flatMap { name -> [String] in
                    let n = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    return n.isEmpty ? [] : [n, String(n.split(separator: " ").first ?? Substring(n))]
                })
            }
            if !(known ?? []).contains(word.lowercased()) { return true }
        }
        return false
    }

    // MARK: - ② 问句

    /// 词表挪到了 `KeeperRules.questionZH / questionEN`（W1b：贴纸那条规则也要排除问句，同一份判据）。
    static func isQuestion(_ text: String) -> Bool {
        KeeperRules.asksSomething(normalized(text))
    }
}
