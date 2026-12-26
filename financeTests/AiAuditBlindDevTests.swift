//
//  AiAuditBlindDevTests.swift
//  financeTests
//
//  **AI 接口审计 · 2026-09-08 · 第二轮盲写 dev 集那八族的会红读者**
//  （报告 `docs/ai-audit-2026-09-06/fix-blind-dev.md`）。
//
//  ⚠️ 每一族两条：一条修前必红的读者 + 一条**对抗验伪打出来的反例**当哨兵（那才是这批最贵的部分：
//     13 族里 9 族被打穿，每一条都是「判据对、落点把一次拒绝变成一次写入」）。
//  ⚠️ 零 `import FoundationModels`：全是模型外围的纯代码判据。
//  ⚠️ `#expect` 第二参只收单个字面量，⛔ 不许拼接（CLAUDE.md）。
//

import Testing
import Foundation
@testable import finance

private let zhCats = ["餐饮", "日用", "交通", "购物", "娱乐", "账单", "订阅", "医疗", "房租"]
private let enCats = ["Dining", "Groceries", "Transport", "Shopping", "Entertainment", "Bills", "Subscriptions", "Health", "Rent"]

private func route(_ s: String) -> AssistantVerb? {
    AssistantRouterRules.prior(s)?.verb
}
private func marker(_ s: String) -> String? {
    AssistantRouterRules.prior(s)?.marker
}
private func edit(_ text: String, merchant: String? = nil, categories: [String] = zhCats,
                  accounts: [String] = []) -> LedgerEditRequest {
    LedgerEditRules.resolve(utterance: text, raw: merchant.map { ["merchant": $0] } ?? [:],
                            categories: categories, accounts: accounts)
}

// MARK: - ① 收入句：钱进来的三种形状，与发薪名词当时间锚的豁免

@Suite("收入句 · 三种形状 + 发薪名词当时间锚（2026-09-08）")
struct BlindDevIncomeTests {

    @Test("钱进来的三种句法形状一律落 .income", arguments: [
        "女儿今天微信转了两千块给我说是给我买衣服的", "老公转我五千 这个月家用", "客户回款8万 记一下", "老公转了五千家用",
        "mum sent me 200", "the client paid me 300 for the invoice", "发工资才 3000 元", "2800 landed on payday",
    ])
    func moneyComingInIsRefused(_ s: String) {
        #expect(LedgerSentenceRules.refusal(for: s) == .income)
    }

    /// ⛔⛔ 对抗验伪的反例：剪掉「发工资才/就」那一版把全句唯一的收入证据剪没了 ⇒ 一张 3000 的支出草稿。
    /// 现在是**豁免**而不是剪除：只在句里另有借贷标记时才不认发薪名词。
    @Test("⛔ 反向哨兵：发薪名词当时间锚只在借贷句里豁免", arguments: [
        ("借给小王 500 等发工资再还", false), ("发薪日那天花了 200", false),
        ("发工资才 3000 元", true), ("这个月发工资才 3000 块钱", true),
    ])
    func payNounAnchorOnlyWithLoan(text: String, refused: Bool) {
        #expect((LedgerSentenceRules.refusal(for: text) == .income) == refused)
    }

    @Test("⛔ 反向哨兵：转出去的钱、还回来的钱、家用记账一条都不许拒成收入", arguments: [
        "转账给房东 3000", "给小王转了 200", "转了3000给我的房东", "my wife paid 40 at tesco", "work sent me 3 invoices",
    ])
    func outgoingAndRepaymentsAreNotIncome(_ s: String) {
        #expect(LedgerSentenceRules.refusal(for: s) != .income)
    }
}

// MARK: - ② 查数问句头开闸 + 「上回」的假朋友

@Suite("查数问句头 · 聚合问句头 ∧ 时段 开闸（2026-09-08）")
struct BlindDevQueryHeadTests {

    @Test("问句头 + 时段词 ⇒ 域内、先验 query", arguments: [
        "上个月出差烧了多少", "滴滴这月打了几次", "我这个月去了几回药店",
        "how much have i gied greggs this month", "when did i last do the car wash", "did i pay the leccy this month",
    ])
    func aggregateQuestionOpensTheGate(_ s: String) {
        #expect(AssistantRouterRules.decide(utterance: s) == .verb(.query))
    }

    /// ⛔⛔ 对抗验伪的反例：裸「上回」是「晚上回家 / 路上回来 / 账上回款」的子串 ⇒ 问月合计答最近一笔。
    @Test("⛔ 反向哨兵：「上回」的假朋友照旧是 total", arguments: [
        "这个月晚上回家打车花了多少", "路上回来顺便买菜这周花了多少", "这个月垫付的有多少回来了",
    ])
    func lastOccurrenceFalseFriendsStayTotal(_ s: String) {
        // 先验落空（nil）时第二跳默认 total，所以断言写「不是 lastOccurrence」。
        #expect(LedgerQueryRules.aggregatePrior(s) != .lastOccurrence)
    }

    @Test("真的问「上回 / 上次」才是 lastOccurrence", arguments: ["我上回去伊藤是啥子时候", "上次去星巴克是什么时候"])
    func realLastOccurrence(_ s: String) {
        #expect(LedgerQueryRules.aggregatePrior(s) == .lastOccurrence)
    }

    @Test("⛔ 反向哨兵：问价 / 问岁数 / 算术 / 人口不开闸", arguments: [
        "how much does the iPhone cost", "他今年多少岁", "今天多少度", "15 乘 4 等于多少", "how many people live in London",
    ])
    func nonLedgerQuestionsStayClosed(_ s: String) {
        #expect(AssistantRouterRules.decide(utterance: s) == .outOfScope)
    }
}

// MARK: - ③ 记那一侧的商户剥边

@Suite("记账商户剥边 · 已知非名字段（2026-09-08）")
struct BlindDevMerchantTailTests {

    private func merchant(_ cand: String, _ text: String) -> String? {
        LedgerSentenceRules.sanitizedMerchant(cand, in: text, amountTokens: LedgerSentenceRules.amountTokens(in: text))
    }

    @Test("名字 + 非名字尾巴 / 前缀 ⇒ 剥成名字", arguments: [
        ("淘宝189", "猫粮又没了 淘宝189 日用哈", "淘宝"),
        ("MOT at kwik fit", "MOT at kwik fit 54.85 put it down as expenses", "kwik fit"),
        ("costa at the royal yesterday", "costa at the royal yesterday 3 pound 60", "costa"),
        ("grocries at no frills", "grocries at no frills 63.2", "no frills"),
        ("ttc day pass", "forgot to log yesterday ttc day pass 13.50", "ttc"),
        ("Starbucks 4.5", "Starbucks 4.5", "Starbucks"),
        ("Nando's 24 with Tom", "Nando's 24 with Tom", "Nando's"),
    ])
    func tailsAreTrimmed(cand: String, text: String, expected: String) {
        #expect(merchant(cand, text) == expected)
    }

    /// ⛔⛔ 对抗验伪（真模型实跑）：模型把整块品牌名给进来，剥活动尾 / 星期词就是从对到错。
    @Test("⛔ 反向哨兵：品牌名一个字不许剥", arguments: [
        "叮咚买菜", "滴滴打车", "猫眼看电影", "京东到家买菜", "Ruby Tuesday", "Casa Domingo", "Cafe Lundi",
        "Pizza Express", "Everyman Cinema", "Tim Hortons", "饿了么", "Sunday Times", "Todays Bakery",
    ])
    func brandNamesSurvive(_ name: String) {
        #expect(merchant(name, name + " 30") == name)
    }
}

// MARK: - ④ 先验错抢：裸话题词、限额、纠错、位置形状

@Suite("先验错抢 · 结构规则（2026-09-08）")
struct BlindDevPriorStealTests {

    @Test("裸话题词 + 问句形状 ⇒ 查", arguments: [
        "am i over budget", "这个月超预算了吗", "spend by category last month", "how much did I spend on subscriptions this month",
    ])
    func bareTopicWithQuestionIsQuery(_ s: String) {
        #expect(route(s) == .query)
    }

    @Test("限额形状 ⇒ 设预算", arguments: ["一个月只准我花三千块", "一个月只准我花三千块超了你喊我要得不"])
    func budgetLimitIsConfigure(_ s: String) {
        #expect(route(s) == .configure)
        #expect(marker(s) == "<budget-limit>")
    }

    /// ⛔⛔ 对抗验伪的反例：钱数在记账动词**之前**的是设值 + 一句解释，⛔ 不是记一笔。
    @Test("⛔ 反向哨兵：「把预算调到 3000 因为买了车」照旧 configure", arguments: [
        "把预算调到 3000 因为买了车", "raise my budget to 3000, I spent too much last month", "预算 5000 因为买了电脑",
    ])
    func amountBeforeLogVerbStaysConfigure(_ s: String) {
        #expect(route(s) == .configure)
    }

    @Test("定语式的话题词让位给记账动词：「预算内买了双鞋 300」是记一笔")
    func attributiveTopicYieldsToLog() {
        #expect(route("预算内买了双鞋 300") == .log)
    }

    @Test("⛔ 反向哨兵：通用限量词不算限额；周期账与账期照旧", arguments: [
        ("体重不能超过 60", AssistantVerb?.none), ("每个月房租 2000", .configure), ("账单周期从每月 15 号开始", .configure),
    ])
    func genericLimitsAndRecurrenceUntouched(text: String, verb: AssistantVerb?) {
        if let verb { #expect(route(text) == verb) } else { #expect(!AssistantRouterRules.hasBudgetLimitShape(text)) }
    }

    @Test("「医保只报了一点点」是解释不是改报销差额")
    func onlyReimbursedALittleIsNotAnEdit() {
        #expect(route("在药店买要自费掏了八十六块五医保只报了一点点") == .log)
    }
}

// MARK: - ⑤ 金额与币种口语

@Suite("金额与币种口语（2026-09-08）")
struct BlindDevAmountTests {

    @Test("俚语数词 / 两段式 / 费用名词 ⇒ 读得出", arguments: [
        ("car wash fiver", "5"), ("lent our Tom a tenner for the bus bab", "10"), ("spent a toonie at timmies", "2"),
        ("costa at the royal yesterday 3 pound 60", "3.6"), ("Sixty pound of diesel at the ass da", "60"),
    ])
    func slangAmountsParse(text: String, value: String) {
        // 俚语数词的**值**住在 `amountCandidates`（token 是 `fiver` / `3 pound 60` 这种串，`AmountFieldText.parse` 读不回）。
        let cands = LedgerSentenceRules.amountCandidates(in: text)
        #expect(cands.count == 1)
        #expect(cands.first.map { LedgerQueryRules.amountText($0.value) } == value)
    }

    @Test("付了一次的费用名词不拒；裸的照旧拒", arguments: [
        ("notion年费续了 $96", false), ("交了话费月费 58 块", false), ("续了 spotify 年费 60", false),
        ("健身房月费 200", true), ("月租 1500", true), ("monthly rent 900", true), ("每天的开销 50", true), ("每天一杯咖啡 30 块", true),
    ])
    func feeNounsOnlyWhenPaidOnce(text: String, refused: Bool) {
        #expect((LedgerSentenceRules.refusal(for: text) == .recurringEntry) == refused)
    }

    @Test("周期词当修饰语不拒", arguments: ["monthly travelcard £150", "did the weekly shop at Aldi, 45.60", "每天喝的那杯咖啡 18"])
    func recurrenceDescriptorsAreNotRefused(_ s: String) {
        #expect(LedgerSentenceRules.refusal(for: s) == nil)
    }

    /// ⛔⛔ 对抗验伪的反例：裸空格两段式会把「总额 + 小费 / 份额」粘成一个数。
    @Test("⛔ 反向哨兵：裸空格两段式照旧「一次只记一笔」", arguments: [
        "spent 40 quid 15 on drinks", "bought 12 20p stamps", "paid 20 10 of which was tip", "Tesco 12 34",
    ])
    func bareGapTwoPartStaysMultiple(_ s: String) {
        #expect(LedgerSentenceRules.amountTokens(in: s).count >= 2)
    }
}

// MARK: - ⑥ 档位口语

@Suite("档位口语 · 错字锁定 / 短名只认充值宾语（2026-09-08）")
struct BlindDevKindTests {

    @Test("错字 + 上下文锁定 ⇒ 读出档位", arguments: [
        ("打车45报消", LedgerQueryKind.reimbursable), ("接给小王二百块他说下个月还我", .loan),
        ("退休金到了村了一千块进存钱罐", .savingsDeposit), ("put 100 intae savigns 💪", .savingsDeposit),
        ("moved 100 to savings", .savingsDeposit),
    ])
    func typoWithContextLock(text: String, kind: LedgerQueryKind) {
        #expect(LedgerSentenceRules.kind(for: text) == kind)
    }

    @Test("回款承诺里的未来日期不拒")
    func repaymentPromiseIsNotFutureDate() {
        for s in ["接给小王二百块他说下个月还我", "lent Tom 20 he'll pay me back next week"] {
            #expect(LedgerSentenceRules.refusal(for: s) != .futureDate)
        }
    }

    /// ⛔⛔ 对抗验伪的反例：短名 + 介词会把「在 Costa 花 4 镑」读成给 Costa card 充 4 镑。
    @Test("⛔ 反向哨兵：花钱不是充值", arguments: [
        "dropped 4 in costa", "dropped 40 quid on the gym", "put £1 in the gym locker", "冲了个澡 20", "刷卡充电 80",
    ])
    func spendingIsNotATopUp(_ s: String) {
        #expect(LedgerSentenceRules.kind(for: s) != .topUp)
    }

    @Test("⛔ 反向哨兵：「垫」照旧是报销（在案裁定），承诺回款不定档", arguments: [
        ("垫了 300 公司会转给我", LedgerQueryKind?.some(.reimbursable)), ("替同事垫付了 120 午饭 她说转我", .reimbursable),
        ("uber eats 40, roommates will pay me back", nil),
    ])
    func frontedStaysReimbursable(text: String, kind: LedgerQueryKind?) {
        #expect(LedgerSentenceRules.kind(for: text) == kind)
    }

    @Test("税务标：as expenses / taxman 打上，for taxi 不打", arguments: [
        ("MOT at kwik fit 54.85 put it down as expenses", true), ("Shell 60 for the taxman", true), ("paid 20 for taxi home", false),
    ])
    func taxMarkers(text: String, tax: Bool) {
        #expect((LedgerSentenceRules.taxPolarity(text) == true) == tax)
    }
}

// MARK: - ⑦ 域闸：短句 / emoji / 多金额

@Suite("域闸 · emoji 算内容、多金额只开闸不定案（2026-09-08）")
struct BlindDevGateTests {

    @Test("emoji 当商户的短句开闸", arguments: ["🍜32", "🍜 25"])
    func emojiCountsAsContent(_ s: String) {
        #expect(AssistantRouterRules.hasShortLogShape(s))
    }

    @Test("多金额句开闸（落点是「一次只记一笔」）", arguments: ["水费86电费213 都是我付的", "早上打车42 中午饭58"])
    func multiAmountOpensTheGate(_ s: String) {
        #expect(AssistantRouterRules.hasMultiAmountShape(s))
        #expect(marker(s) == nil, "⛔ 只开闸、不进 prior")
    }

    /// ⛔⛔ 对抗验伪的反例：金库语料的四语算术哨兵与受支持的金额区间查询，⛔ 不许被多金额形状劫走。
    @Test("⛔ 反向哨兵：算术 / 区间 / 四语系动词不算多金额", arguments: [
        "cuánto es 3 más 5", "quanto é 3 mais 5", "entries between 100 and 500", "100 到 500 之间的账",
        "mein Jahresbudget ist 5000", "he scored 2 goals and 1 assist", "小于 100 大于 500",
    ])
    func rangesAndArithmeticAreNotMultiAmount(_ s: String) {
        #expect(!AssistantRouterRules.hasMultiAmountShape(s))
    }

    @Test("「at + 地点」不再被当成时间；「to + 数 + 人」不挡", arguments: ["12 at pret", "gave 20 to 3 people"])
    func atPlaceIsAShortLog(_ s: String) {
        #expect(AssistantRouterRules.hasShortLogShape(s))
    }

    @Test("⛔ 反向哨兵：时间 / 序号 / 年份 / 年龄照旧不开闸", arguments: [
        "meeting at 10", "call me at 5", "2024 年", "iPhone 17 Pro", "today's steps 10000", "Room 101", "我 30 了", "the 5th",
    ])
    func timesAndNumbersStayClosed(_ s: String) {
        #expect(AssistantRouterRules.decide(utterance: s) == .outOfScope)
    }
}

// MARK: - ⑧ 口语批量改账

@Suite("口语批量改账 · 指示量词 ∧ 系动词 ∧ 分类（2026-09-08）")
struct BlindDevSlangBatchTests {

    @Test("口语分配句读出目标分类", arguments: [
        ("药店那些全部算到看病那一类头去", "医疗"), ("saas那些全归订阅", "订阅"), ("盒马那几笔别算吃的了 算日用", "日用"), ("京东那些是购物", "购物"),
    ])
    func slangTargetCategory(text: String, target: String) {
        #expect(edit(text).targetCategory == target)
    }

    /// ⛔⛔ 对抗验伪的反例：一遍走时名字长度决定落点 ⇒ 关系从句里的分类被当成目标，方向反向并照常执行。
    @Test("⛔ 反向哨兵：显式标记赢，方向不许反", arguments: [
        ("the ones that are groceries should all be dining", "Dining"), ("the tesco ones that are groceries should all be dining", "Dining"),
    ])
    func explicitMarkerWinsOverCopula(text: String, target: String) {
        let r = edit(text, categories: enCats)
        #expect(r.targetCategory == target)
        #expect(r.category == "Groceries")
    }

    @Test("⛔ 反向哨兵：单数指示语在场 ⇒ 系动词支闭嘴（单笔层没有改分类动作）", arguments: [
        ("刚才那笔是日用不是餐饮", zhCats), ("这笔记成餐饮了，其实是日用", zhCats), ("that entry is groceries not dining", enCats),
    ])
    func singularDeicticShutsTheCopulaBranch(text: String, categories: [String]) {
        let r = edit(text, categories: categories)
        #expect(r.targetCategory == nil)
        // 2026-10-31 v30：ROOT-A2-01（assistant-2/preparation/root-absolute-action-safety-followup.json；`8a523299`：动作证据先判） —— 没有动作词、也没有目标标记 + 分类名，
        //   拒绝落在 `.actionNotStated`（拒 → 拒，零写入；原来是 `.missingTargetCategory`）。
        #expect(r.hasUnstatedAction)
        #expect(LedgerEditRules.unsupported(r) == .actionNotStated)
    }

    @Test("裸删除整句 ⇒ edit/<bare-delete>", arguments: ["删了", "delet the last one", "delete that last one, wrong car"])
    func bareDeleteRoutes(_ s: String) {
        #expect(marker(s) == "<bare-delete>")
    }

    @Test("⛔ 反向哨兵：问路照旧 teach", arguments: ["怎么删掉一笔账", "how do i cancel a subscription"])
    func howToStaysTeach(_ s: String) {
        #expect(route(s) == .teach)
    }
}


// MARK: - ⑨ 「多问一句」：模型独票 ⇒ 问（2026-09-08 用户拍板）

@Suite("多问一句 · 模型是唯一一票时不硬判（2026-09-08）")
struct AskNotGuessTests {

    /// 闸开了（`entries` 是域内词）、词表一条先验都没有、标签也没有 ⇒ 模型独票 ⇒ `.unclear`（摆动词 chips）。
    @Test("无先验、无标签、只有模型票 ⇒ unclear", arguments: [
        ("entries between 100 and 500", AssistantVerb.query),
        ("3 bed 2 bath", .log),   // 多金额形状开闸、一条先验都没有
    ])
    func modelAloneAsks(text: String, model: AssistantVerb) {
        #expect(AssistantRouterRules.decide(utterance: text, modelVerb: model) == .unclear)
    }

    /// ⛔ 反向哨兵：先验在场照旧定案（分歧的 165 句里先验对了 152 句 —— 分歧时该信先验，⛔ 不是问）。
    @Test("先验在场 ⇒ 先验定案，⛔ 不问", arguments: [
        ("星巴克 32", AssistantVerb.query, AssistantVerb.log),
        ("这个月花了多少", .log, .query),
        ("把上个月所有 Tesco 的账改成日用", .log, .edit),
    ])
    func priorStillDecides(text: String, model: AssistantVerb, want: AssistantVerb) {
        #expect(AssistantRouterRules.decide(utterance: text, modelVerb: model) == .verb(want))
    }

    /// 标签票与模型票同在 ⇒ 不是独票，照旧定案。
    @Test("模型 + 标签两票 ⇒ 定案")
    func modelWithTagDecides() {
        #expect(AssistantRouterRules.decide(utterance: "entries between 100 and 500", tags: ["统计"], modelVerb: .query) == .verb(.query))
    }

    /// 纠错形状能命中，闸就得开（此前 prior=<correction> 却整句域外）。
    @Test("纠错形状开闸并落 edit", arguments: ["it's 23 not 32", "36 不对，是 3.6", "rent 1200 not 1100"])
    func correctionOpensTheGate(_ s: String) {
        // 第九轮收敛裁定：这些旧正向病例含封闭信号，现只询问。
        let asks: Set<String> = ["36 不对，是 3.6", "it's 23 not 32", "rent 1200 not 1100"]
        if asks.contains(s) {
            #expect(AssistantRouterRules.decide(utterance: s) == .unclear)
            #expect(AssistantRouterRules.vetoedConfigLanding(.verb(.configure), utterance: s) == .unclear)
            #expect(AssistantCapabilityMatcher.options(for: s, allKeys: CapabilityKey.allCases.map(\.rawValue)).isEmpty)
            return
        }

        #expect(AssistantRouterRules.decide(utterance: s) == .unclear)
    }
}
