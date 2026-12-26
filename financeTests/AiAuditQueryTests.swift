//
//  AiAuditQueryTests.swift
//  financeTests
//
//  2026-09-06 AI 接口审计批 · 「查」那一跳**代码侧**修复的读者。
//  每条修法一条会红的读者 + 一条反向哨兵（查询侧的坏方向是「凭空多一个过滤维把答案静默砍半」
//  与「静默换成另一个问题」；宁可少一维、宁可一次明确拒绝）。
//  ⛔ **零 `import FoundationModels`** —— 判据全在 `LedgerQueryRules` 的纯函数上。
//  修法与理由见 `docs/ai-audit-2026-09-06/fix-query.md`（仓内副本，与 scratchpad 原件逐字相同、只多文首一段现状注）。
//

import Testing
import Foundation
@testable import finance

// MARK: - ① 绝对日期 / 滚动天窗：形状判据（⛔ 不是裸序数词表）

@Suite("AI 审计 · 查 · ① 绝对日期与滚动天窗")
struct AiAuditQueryUnsupportedPeriodTests {

    @Test("绝对日期一律落 unsupportedPeriod（中英两半：3 月 / 3 月 5 日 / in March / on 5 March / 5th）")
    func absoluteDatesRefuse() {
        let sentences = [
            "3 月花了多少",
            "3 月 5 日那天花了多少",
            "3月5号买了什么",
            "2025 年花了多少",
            "how much did I spend in March",
            "how much did I spend on March 5th",
            "on 5 March how much did I spend",
            "how much did I spend on the 21st",
            "how much did I spend on 5/3",
        ]
        for text in sentences {
            #expect(LedgerQueryRules.refusal(for: text) == .unsupportedPeriod,
                    "绝对日期必须拒，⛔ 不许静默答成本期合计")
        }
    }

    @Test("绝对季度一律落 unsupportedPeriod（第三季度 / 3 季度 / Q3）")
    func absoluteQuartersRefuse() {
        for text in ["第三季度花了多少", "3 季度花了多少", "how much did I spend in Q3"] {
            #expect(LedgerQueryRules.refusal(for: text) == .unsupportedPeriod,
                    "绝对季度不在词表档里")
        }
    }

    @Test("数字天窗与 fortnight 落 unsupportedPeriod（滚动窗不是自然日 / 自然周）")
    func rollingWindowsRefuse() {
        for text in ["最近 30 天花了多少", "近 7 天花了多少",
                     "how much in the last 14 days", "how much have I spent in the last fortnight"] {
            #expect(LedgerQueryRules.refusal(for: text) == .unsupportedPeriod,
                    "滚动天窗映射到自然周就是静默答了另一段时间")
        }
    }

    // ⭐⭐ 反向哨兵：**原型那 31 条裸序数（`1st`…`31st`）撞过的那一族**。
    //    归一化删空白后「£30 this month」= `£30thismonth`，里面夹着 `30th` ——
    //    一句最普通的金额区间问句被判成「这段时间我查不了」。
    @Test("哨兵：金额后面紧跟 this/that 的句子⛔ 不许被当成绝对日期")
    func amountFollowedByThisIsNotADate() {
        let sentences = [
            "how much did I spend on things between £10 and £30 this month",
            "how much over £7 this month",
            "entries over £13 this week",
            "how much over £21 this quarter",
            "how much did I spend on things over £50 this month",
        ]
        for text in sentences {
            #expect(LedgerQueryRules.refusal(for: text) != .unsupportedPeriod,
                    "⛔ 裸序数子串又把金额吃成日期了")
        }
    }

    @Test("哨兵：引擎有的相对时段一个都不许被误拒（本期 / 上季 / 近三个月 / 上上个月）")
    func supportedPeriodsAreNeverRefused() {
        let sentences = [
            "这个月花了多少", "上个月花了多少", "上一季度花了多少", "近三个月花了多少",
            "上上个月花了多少", "去年花了多少", "今年花了多少",
            "how much this month", "how much last quarter", "how much in the last 3 months",
            "how much last year", "how much did i spend last wk",
        ]
        for text in sentences {
            #expect(LedgerQueryRules.refusal(for: text) == nil,
                    "域内误拒是最该盯的一格（简报 §2-8）")
        }
    }

    @Test("哨兵：`since January` = 年初到现在，⛔ 不许当成绝对日期拒掉")
    func sinceJanuaryIsThisYear() {
        #expect(LedgerQueryRules.refusal(for: "how much have I spent since January") == nil,
                "since January 在任何一个月问出来都等于今年以来")
        #expect(LedgerQueryRules.periodPrior("how much have I spent since January") == .thisYear,
                "它落在 thisYear 这一档上")
    }

    @Test("哨兵：`may` 与三字母缩写单独出现⛔ 不算月份（maybe / supermarket / separate）")
    func ambiguousMonthWordsNeedADayNumber() {
        for text in ["maybe how much this month", "how much at the supermarket this month",
                     "how much on separate entries this month", "how much on my mars bar habit"] {
            #expect(LedgerQueryRules.unsupportedDateShape(text) == false,
                    "拉丁短词按整词判（红线 §2-4）")
        }
        #expect(LedgerQueryRules.unsupportedDateShape("how much on may 5") == true,
                "贴着日号时才算月份")
    }
}

// MARK: - ② 金额区间：读不出阈值 ⇒ 一次明确拒绝

@Suite("AI 审计 · 查 · ② 金额阈值")
struct AiAuditQueryAmountFilterTests {

    @Test("根本没有阈值的问法落 amountFilter（最贵的一笔 / most expensive）")
    func noThresholdRefuses() {
        for text in ["这个月最贵的一笔是哪个", "上个月最大的一笔多少",
                     "what was my most expensive purchase this month",
                     "show me the biggest purchase this year"] {
            #expect(LedgerQueryRules.refusal(for: text) == .amountFilter,
                    "没有阈值的「挑一笔」这条链路做不了")
        }
    }

    @Test("写出来的阈值（不是阿拉伯数字）落 amountFilter")
    func spelledThresholdRefuses() {
        for text in ["how many entries over a hundred this year",
                     "did I spend more than a tenner on anything this week",
                     "超过一万的有几笔"] {
            #expect(LedgerQueryRules.refusal(for: text) == .amountFilter,
                    "阈值读不出来就该拒，⛔ 不许把整条区间忽略掉")
        }
    }

    @Test("哨兵：阈值读得出来时⛔ 不许拒（W3 的裁定：让位给执行）")
    func parsedBoundsAreNeverRefused() {
        for text in ["这个月超过 50 的有几笔", "how much over £50 this month",
                     "how much did I spend on things between £10 and £30 this month",
                     "entries at most £5 this month"] {
            #expect(LedgerQueryRules.refusal(for: text) != .amountFilter,
                    "读得出阈值就该执行（`amountBounds`）")
        }
    }

    @Test("哨兵：商户榜的门面问法⛔ 不许被金额档吃掉（「花得最多」不是阈值）")
    func topMerchantQuestionsAreNotAmountFilters() {
        for text in ["哪家店花得最多", "这个月哪家店花得最多",
                     "which shop did I spend the most at this month"] {
            #expect(LedgerQueryRules.refusal(for: text) == nil,
                    "⛔ 「花得最多」一个字都不许进 amountFilter")
        }
    }
}

// MARK: - ③ 预测 / 退款榜两族拒绝

@Suite("AI 审计 · 查 · ③ 预测与退款榜")
struct AiAuditQueryOtherRefusalTests {

    @Test("预测式问法落 averageOrForecast（at this rate / will I spend）")
    func forecastRefuses() {
        for text in ["at this rate how much will I spend this month",
                     "am I on track to spend more this month",
                     "照这样下去这个月要花多少"] {
            #expect(LedgerQueryRules.refusal(for: text) == .averageOrForecast,
                    "引擎不做预测，静默答成已花合计是个假答案")
        }
    }

    @Test("退款榜落 merchantNetRanking（refunded me the most）")
    func refundRankingRefuses() {
        for text in ["which shop refunded me the most", "哪家退款最多"] {
            #expect(LedgerQueryRules.refusal(for: text) == .merchantNetRanking,
                    "topMerchants 只吃正支出（契约 §1）")
        }
    }

    @Test("哨兵：普通问句一句都不许落进这两族")
    func plainQuestionsAreNeverRefused() {
        for text in ["这个月花了多少", "how much did I spend this month",
                     "which shop did I spend the most at last month"] {
            #expect(LedgerQueryRules.refusal(for: text) == nil,
                    "域内误拒是最该盯的一格")
        }
    }
}

// MARK: - ④ 时段先验

@Suite("AI 审计 · 查 · ④ 时段先验")
struct AiAuditQueryPeriodTests {

    @Test("口语「大前月」= 上上个月")
    func colloquialMonthBeforeLast() {
        #expect(LedgerQueryRules.periodPrior("大前月花了多少") == .monthBeforeLast,
                "先验落空时模型会填 lastPeriod —— 静默答了上个月")
        #expect(LedgerQueryRules.periodPrior("大前个月花了多少") == .monthBeforeLast,
                "同一族的第二种写法")
    }

    @Test("「自然月」是口径修饰语：自然月 + 上个月 = 上一个自然月")
    func calendarMonthQualifierCombines() {
        #expect(LedgerQueryRules.periodPrior("按自然月算上个月花了多少") == .lastCalendarMonth,
                "两个信号都是用户亲口说的，合成一档")
        #expect(LedgerQueryRules.periodPrior("上个月的自然月花了多少") == .lastCalendarMonth,
                "语序换一下也一样")
    }

    @Test("哨兵：只说「自然月」时仍是本自然月，只说「上个月」时仍是账单周期档")
    func calendarMonthQualifierDoesNotLeak() {
        #expect(LedgerQueryRules.periodPrior("本自然月花了多少") == .thisCalendarMonth,
                "⛔ 别把修饰语单独出现也拽成上一期")
        #expect(LedgerQueryRules.periodPrior("按自然月算这个月花了多少") == .thisCalendarMonth,
                "修饰语 + 本期 仍是本自然月")
        #expect(LedgerQueryRules.periodPrior("上个月花了多少") == .lastPeriod,
                "没有修饰语时是账单周期口径")
    }

    @Test("英式缩写 last wk / this wk 读得出周")
    func weekAbbreviations() {
        #expect(LedgerQueryRules.periodPrior("how much did i spend last wk") == .lastWeek,
                "原型上先验落空，模型给了 last3Months")
        #expect(LedgerQueryRules.periodPrior("how much this wk") == .thisWeek,
                "中英同批（`this wk`）")
    }

    @Test("差额问句：参照从句被剪掉之后，时段是被问的那一段（周 / 年）")
    func deltaBaselineIsTrimmed() {
        #expect(LedgerQueryRules.aggregatePrior("这周比上周多花了多少") == .delta,
                "「多花了」是差额")
        #expect(LedgerQueryRules.periodPrior("这周比上周多花了多少", aggregate: .delta) == .thisWeek,
                "问的是这周，上周只是基线")
        #expect(LedgerQueryRules.aggregatePrior("how much more did I spend this week than last week") == .delta,
                "英文半边同批")
        #expect(LedgerQueryRules.periodPrior("how much more did I spend this week than last week",
                                             aggregate: .delta) == .thisWeek,
                "⛔ 不许答成上周 vs 上上周")
        #expect(LedgerQueryRules.periodPrior("how much more have I spent this year than last year",
                                             aggregate: .delta) == .thisYear,
                "年那一对同理")
    }

    @Test("哨兵：不是差额的句子里，「上周」照旧是上周")
    func nonDeltaWeekIsUntouched() {
        #expect(LedgerQueryRules.periodPrior("上周花了多少") == .lastWeek,
                "⛔ 剪刀只在 aggregate == .delta 时开")
        #expect(LedgerQueryRules.periodPrior("how much did I spend last week") == .lastWeek,
                "英文同理")
    }
}

// MARK: - ⑤ 聚合先验

@Suite("AI 审计 · 查 · ⑤ 聚合先验")
struct AiAuditQueryAggregateTests {

    @Test("「几笔」那一族的英文名词形态落 count")
    func countNouns() {
        #expect(LedgerQueryRules.aggregatePrior("how many purchases last week") == .count,
                "问的是笔数不是金额")
        #expect(LedgerQueryRules.aggregatePrior("how many transactions this month") == .count,
                "同族")
    }

    @Test("哨兵：`how many <币种>` 问的是金额，⛔ 不许判成笔数")
    func howManyCurrencyIsTotal() {
        #expect(LedgerQueryRules.aggregatePrior("how many dollars did I spend this year") != .count,
                "⛔ 裸 how many 一个字都不许收")
        #expect(LedgerQueryRules.aggregatePrior("how many pounds did I spend this month") != .count,
                "同族")
        let q = LedgerQueryRules.resolve(utterance: "how many dollars did I spend this year",
                                         raw: [:], categories: ["Dining"], currencies: ["USD", "GBP"])
        #expect(q.aggregate == .total, "先验落空时落回默认档 total")
        #expect(q.currency == "USD", "币种维由代码先验读出来")
    }

    @Test("`top N merchants` 形状落 topMerchants（词表匹配不到中间那个数字）")
    func topRankingShape() {
        #expect(LedgerQueryRules.aggregatePrior("top 5 merchants") == .topMerchants,
                "归一化只删空白不删数字")
        #expect(LedgerQueryRules.aggregatePrior("top 10 shops this month") == .topMerchants,
                "同族")
        #expect(LedgerQueryRules.aggregatePrior("前 5 家店花了多少") == .topMerchants,
                "中英同批")
    }

    @Test("哨兵：没有商户名词时 `top` 不许触发商户榜")
    func topAloneIsNotTopMerchants() {
        #expect(LedgerQueryRules.matchesTopRankingShape("top up my gym card by 50") == false,
                "`top up` 是充值不是排行")
        #expect(LedgerQueryRules.matchesTopRankingShape("how much did I spend this month") == false,
                "普通问句不许命中形状")
    }
}

// MARK: - ⑥ 档位与结清状态

@Suite("AI 审计 · 查 · ⑥ 档位与结清")
struct AiAuditQueryKindTests {

    @Test("`unclaimed` 落 reimbursable（词组 `claimed back` 认不到它）")
    func unclaimedIsReimbursable() {
        #expect(LedgerQueryRules.kindPrior("how much is still unclaimed") == .reimbursable,
                "kind 空 ⇒ 结清维被 settleStateApplies 整格丢掉")
    }

    @Test("「结清」落 loan（本 App 里它只属于借贷那一档）")
    func settleWordIsLoan() {
        #expect(LedgerQueryRules.kindPrior("还有多少没结清") == .loan,
                "没有档位时这一维会被整格丢掉，答成本期合计")
        #expect(LedgerQueryRules.kindPrior("跟小李的账还有多少没结清") == .loan,
                "对手方切段只在 .loan 档下启用")
    }

    @Test("哨兵：说了「垫付 / 报销」时仍是 reimbursable（有序表，⛔ 别把结清族挪到它前面）")
    func reimbursableWinsOverSettleWord() {
        #expect(LedgerQueryRules.kindPrior("垫付的都结清了吗") == .reimbursable,
                "表序护着这一格")
        #expect(LedgerQueryRules.kindPrior("how much of my expense claims is not settled") == .reimbursable,
                "英文同理")
    }

    @Test("排除式说法落 plain（excluding / 不算 / 除了）")
    func exclusionIsPlain() {
        #expect(LedgerQueryRules.kindPrior("excluding expense claims, how much did I spend this month") == .plain,
                "用户说别算报销的，⛔ 不许答成只算报销的")
        #expect(LedgerQueryRules.kindPrior("不算垫付这个月花了多少") == .plain,
                "中文同批")
        #expect(LedgerQueryRules.kindPrior("除了借出去的，这个月花了多少") == .plain,
                "同族")
    }

    @Test("哨兵：`not reimbursed` 是结清状态的否定，⛔ 不是排除")
    func negatedStateIsNotExclusion() {
        #expect(LedgerQueryRules.kindPrior("how much is not reimbursed yet") == .reimbursable,
                "⛔ not / 没 / 还没 一个都不许进排除词表")
        #expect(LedgerQueryRules.kindPrior("还没报销的有多少") == .reimbursable,
                "中文同理")
    }

    @Test("结清状态：owes me ⇒ outstanding；been reimbursed ⇒ settled")
    func settleStatePriors() {
        #expect(LedgerQueryRules.settleStatePrior("who owes me money") == .outstanding,
                "现在时的 owes me 语义就是还欠着")
        #expect(LedgerQueryRules.settleStatePrior("how much have I been reimbursed this year") == .settled,
                "问的是回来了多少")
    }

    @Test("哨兵：否定式必须先被 outstanding 吃掉（⛔ 不许把「还没回来」答成「已经回来」）")
    func negatedReimbursedStaysOutstanding() {
        #expect(LedgerQueryRules.settleStatePrior("how much have I not been reimbursed for") == .outstanding,
                "有序表：outstanding 在 settled 之前")
        #expect(LedgerQueryRules.settleStatePrior("haven't been reimbursed for this yet") == .outstanding,
                "同族")
    }
}

// MARK: - ⑦ 对手方切段（借贷档的 merchant 格）

@Suite("AI 审计 · 查 · ⑦ 对手方切段")
struct AiAuditQueryCounterpartyTests {

    @Test("中文「X 欠我」形态切得出人名")
    func cjkCounterparty() {
        #expect(LedgerQueryRules.counterpartyPriorCJK("老王还欠我多少") == "老王",
                "模型在这种句子上整格漏抽")
        #expect(LedgerQueryRules.counterpartyPriorCJK("小李欠我多少钱") == "小李",
                "同族")
    }

    @Test("哨兵：切不出两个字时整条落空（⛔ 别把「月」当成人名）")
    func cjkCounterpartyNeedsTwoCharacters() {
        #expect(LedgerQueryRules.counterpartyPriorCJK("这个月还欠我多少") == nil,
                "剪掉功能字后只剩一个「月」")
        #expect(LedgerQueryRules.counterpartyPriorCJK("他还欠我多少") == nil,
                "单字代词不是对手方")
    }

    @Test("英文 `does X owe me` / `X still owes me` 切得出人名")
    func latinCounterparty() {
        #expect(LedgerQueryRules.counterpartyPriorLatin("how much does Tom owe me") == "Tom",
                "按词切（归一化删空白之后切不出来）")
        #expect(LedgerQueryRules.counterpartyPriorLatin("how much does Anna still owe me") == "Anna",
                "跳过 still")
    }

    @Test("哨兵：没点名任何人时整条落空（who / I / people）")
    func latinCounterpartyStopWords() {
        #expect(LedgerQueryRules.counterpartyPriorLatin("who owes me money") == nil,
                "who 是停用词")
        #expect(LedgerQueryRules.counterpartyPriorLatin("how much do I owe people") == nil,
                "第一人称同理")
    }
}

// MARK: - ⑧ resolve：三条代码先验的顺序

@Suite("AI 审计 · 查 · ⑧ resolve 的先验顺序")
struct AiAuditQueryResolveTests {

    private let categories = ["餐饮", "购物", "Dining", "Groceries"]
    private let currencies = ["GBP", "CNY", "EUR", "USD"]

    @Test("档位 / 结清落定时默认全部时间，⛔ 模型那一格不许压过它")
    func allTimeDefaultBeatsModelPeriod() {
        let q = LedgerQueryRules.resolve(utterance: "how much is still unclaimed",
                                         raw: ["period": "thisPeriod"],
                                         categories: categories, currencies: currencies)
        #expect(q.period == .allTime, "一笔三个月前垫的钱今天照样没回来")
        #expect(q.kind == .reimbursable, "档位由代码先验读出来")
        #expect(q.settleState == .outstanding, "结清维跟着档位成立")
    }

    @Test("哨兵：用户点了时段时，模型那一格仍然让位给先验；没有任何时段词的普通句落本期")
    func explicitPeriodStillWins() {
        let named = LedgerQueryRules.resolve(utterance: "how much have I been reimbursed this year",
                                             raw: ["period": "lastPeriod"],
                                             categories: categories, currencies: currencies)
        #expect(named.period == .thisYear, "先验永远排在最前")
        // ⭐ 2026-09-22 改判：修前这里期望 `.lastPeriod`（「没有任何代码信号时才轮到模型那一格」）。
        //   AFM 3 实测正是在这种句子上把 `period` 凭空填成 `lastPeriod`（碑在
        //   `LedgerQueryRules.mentionsPeriodWord`）：句里一个时段词都没有 ⇒ 模型那一格整格不看。
        let plain = LedgerQueryRules.resolve(utterance: "how much did I spend",
                                             raw: ["period": "lastPeriod"],
                                             categories: categories, currencies: currencies)
        #expect(plain.period == .thisPeriod, "没有任何时段词时模型那一格不看，落默认本期")
    }

    @Test("币种：说出来的那一支由代码读，⛔ 不等模型")
    func currencyCodePrior() {
        let q = LedgerQueryRules.resolve(utterance: "how many dollars did I spend this year",
                                         raw: [:], categories: categories, currencies: currencies)
        #expect(q.currency == "USD", "模型那一格整格没给时，币种维不该丢")
    }

    @Test("哨兵：一支都没说 / 说了两支时，币种维一个字都不填")
    func currencyPriorStaysSilent() {
        let none = LedgerQueryRules.resolve(utterance: "how much did I spend this month",
                                            raw: [:], categories: categories, currencies: currencies)
        #expect(none.currency == nil, "凭空一支币种会把答案静默过滤成 0")
        let two = LedgerQueryRules.resolve(utterance: "how much is 5 EUR in USD",
                                           raw: [:], categories: categories, currencies: currencies)
        #expect(two.currency == nil, "换汇不是这条链路的事")
    }

    @Test("分类：名字被逐字说出来时由代码读，⛔ 不等模型")
    func categoryCodePrior() {
        let zh = LedgerQueryRules.resolve(utterance: "餐饮里哪家店花得最多",
                                          raw: [:], categories: categories, currencies: currencies)
        #expect(zh.category == "餐饮", "模型整格没给时，说出口的分类不该丢")
        #expect(zh.aggregate == .topMerchants, "聚合仍是商户榜")
        let en = LedgerQueryRules.resolve(utterance: "which shop did I spend the most at for Dining last month",
                                          raw: [:], categories: categories, currencies: currencies)
        #expect(en.category == "Dining", "英文同批")
    }

    @Test("哨兵：一个分类名都没说时⛔ 不许有分类维")
    func categoryPriorStaysSilent() {
        let q = LedgerQueryRules.resolve(utterance: "上个月总共花了多少钱啊",
                                         raw: ["category": "餐饮"],
                                         categories: categories, currencies: currencies)
        #expect(q.category == nil, "残余闸挡的就是这个（语气词不算「多说了一个词」）")
        let en = LedgerQueryRules.resolve(utterance: "breakdown by category this month",
                                          raw: ["category": "Groceries"],
                                          categories: categories, currencies: currencies)
        #expect(en.category == nil, "`breakdown` 是问句的架子不是品类名")
    }
}

// MARK: - ⑨ 残余闸：短功能词按词边界剪

@Suite("AI 审计 · 查 · ⑨ 残余闸")
struct AiAuditQueryResidualGateTests {

    @Test("按卡求和的句子剪完不该剩内容（i / on / my 不是「多说了一个词」）")
    func shortWordsAreNotContent() {
        #expect(LedgerQueryRules.hasContentBeyondMarkers("how much did I spend on my Gym card last month",
                                                         account: "Gym card") == false,
                "剩下的 i + on + my 让模型凭空填的分类拿到了放行")
        #expect(LedgerQueryRules.hasContentBeyondMarkers("上个月总共花了多少钱啊") == false,
                "句末语气词同理")
        #expect(LedgerQueryRules.hasContentBeyondMarkers("借出去的钱一共多少") == false,
                "剪掉借出之后只剩一个介词「去」")
        #expect(LedgerQueryRules.hasContentBeyondMarkers("excluding expense claims, how much did I spend this month") == false,
                "排除词也是「认得出来的东西」")
        #expect(LedgerQueryRules.hasContentBeyondMarkers("不算垫付这个月花了多少") == false,
                "中文同批")
    }

    @Test("哨兵：真的多说了一个词时照旧放行（语义推理那条路一个字不受影响）")
    func realContentStillPasses() {
        #expect(LedgerQueryRules.hasContentBeyondMarkers("这个月吃饭花了多少") == true,
                "「吃饭」→ 餐饮是本轮的门面句")
        #expect(LedgerQueryRules.hasContentBeyondMarkers("how much did I spend on groceries this month") == true,
                "英文同理")
        #expect(LedgerQueryRules.hasContentBeyondMarkers("how much at Waitrose this month",
                                                         merchant: nil) == true,
                "店名也算内容（它会走商户那一格）")
    }

    @Test("哨兵：短词按整词剪，⛔ 不许在真词里剪出洞（dining / Nando's / important）")
    func shortWordStrippingKeepsRealWords() {
        let stripped = LedgerQueryRules.strippingShortLatinWords("how much at Nando's on dining in April")
        #expect(stripped.contains("Nando's"), "⛔ 别把 on 从 Nando's 里剪掉")
        #expect(stripped.contains("dining"), "⛔ 别把 in 从 dining 里剪掉")
        #expect(stripped.contains("April"), "⛔ 别把 a 从 April 里剪掉")
    }
}

// MARK: - ⑨ AFM 3 适配（2026-09-22）：无时段词 ⇒ 时段由代码定；已知商户先验；金额短语不是店名

/// 病例是评测台在 AFM 3 上的实测（`scratchpad/afm3-2026-09-22/adapt/actual/P7.diff`）：
/// 句里一个时段词都没有的五句被填成 `lastPeriod` / `last12Months`、「在 Tesco」的商户格整格留空。
/// 修法全是**模型无关**的代码先验（碑在 `LedgerQueryRules.mentionsPeriodWord` /
/// `knownMerchantPrior` / `looksLikeAmountClause`），AFM 2 golden 离线回放零变化。
@Suite("AI 审计 · 查 · ⑨ AFM 3 适配：时段默认由代码定 + 已知商户先验")
struct AiAuditQueryAfm3Tests {

    private let categories = ["餐饮", "购物", "Dining", "Groceries"]
    private let currencies = ["GBP", "CNY", "EUR", "USD"]
    private let merchants = ["Tesco", "星巴克", "Costa", "Uber", "Tesco Express", "老王"]

    private func query(_ text: String,
                       raw: [String: String] = [:],
                       merchants: [String] = []) -> LedgerQuery {
        LedgerQueryRules.resolve(utterance: text, raw: raw, categories: categories,
                                 currencies: currencies, merchants: merchants)
    }

    @Test("句里一个时段词都没有 ⇒ 模型那一格整格不看，落默认本期（P7 五句的形状）", arguments: [
        ("钱都花在哪些分类了", "lastPeriod"),
        ("哪家店花得最多", "lastPeriod"),
        ("超过 100 块的都有哪些", "last12Months"),
        ("what's still outstanding on my expenses", "lastPeriod"),
        ("Change all my Asda entries to Groceries", "lastPeriod"),
    ])
    func wordlessSentenceIgnoresModelPeriod(text: String, modelPeriod: String) {
        #expect(LedgerQueryRules.mentionsPeriodWord(text) == false, "这句话里不该有任何时段词")
        #expect(query(text, raw: ["period": modelPeriod]).period == .thisPeriod,
                "无时段词的句子由代码给默认档")
    }

    @Test("`lastOccurrence` 的默认档仍是全部时间，模型那一格压不过它")
    func lastOccurrenceDefaultsToAllTime() {
        let q = query("上次在星巴克花了多少", raw: ["period": "lastPeriod"])
        #expect(q.aggregate == .lastOccurrence)
        #expect(q.period == .allTime, "「上次」问的是有史以来最近的那一次")
    }

    @Test("⛔ 反向哨兵：句里有时段词的一律照旧走先验（模型那一格既压不过也用不着）", arguments: [
        ("去年一共花了多少", LedgerQueryPeriod.lastYear),
        ("最近三个月一共花了多少", .last3Months),
        ("按自然月算这个月花了多少", .thisCalendarMonth),
        ("上上个月一共花了多少", .monthBeforeLast),
        ("有史以来一共花了多少", .allTime),
        ("how much did I spend last wk", .lastWeek),
    ])
    func periodWordsStillWin(text: String, expected: LedgerQueryPeriod) {
        #expect(LedgerQueryRules.mentionsPeriodWord(text), "这句话里有时段词")
        #expect(query(text, raw: ["period": "thisPeriod"]).period == expected)
    }

    @Test("诱饵句「上上周」算有时段词 —— 它走自己的碑（查这边先被拒），⛔ 不走无时段词那条默认")
    func decoyCountsAsAPeriodWord() {
        #expect(LedgerQueryRules.mentionsPeriodWord("上上周花了多少"))
        #expect(LedgerQueryRules.mentionsPeriodWord("how much did I spend the week before last"))
        #expect(LedgerQueryRules.refusal(for: "上上周花了多少") == .unsupportedPeriod)
    }

    @Test("「所有 / 全部」本身不是全时段词：只有「所有账 / 有史以来」那一族才是 allTime")
    func bareAllIsNotAllTime() {
        #expect(LedgerQueryRules.mentionsPeriodWord("所有 Costa 花了多少") == false)
        #expect(query("所有 Costa 花了多少", raw: ["period": "allTime"]).period == .thisPeriod,
                "裸「所有」修饰的是商户，不是账本")
        #expect(LedgerQueryRules.periodPrior("所有账一共多少") == .allTime)
    }

    @Test("已知商户先验：模型整格留空时从账本名单里补回来（P7 `q-merchant-filter` 的形状）", arguments: [
        ("这个月在 Tesco 花了多少", "Tesco"),
        ("这个月在Tesco花了多少", "Tesco"),
        ("how much at tesco last year", "Tesco"),
        ("上次在星巴克花了多少", "星巴克"),
        ("跟老王的账还欠我多少", "老王"),
    ])
    func knownMerchantFillsTheGap(text: String, expected: String) {
        #expect(query(text, merchants: merchants).merchant == expected,
                "回的是账本里的拼写（大小写 / 汉字贴着都算命中）")
    }

    @Test("⛔ 反向哨兵：词边界 / 两家并存 / 没有地点介词 ⇒ 一个字都不填", arguments: [
        "how much at ubereats this month",
        "how much at Tesco and Costa this month",
        "Tesco 这个月花了多少",
    ])
    func knownMerchantStaysConservative(text: String) {
        #expect(query(text, merchants: merchants).merchant == nil,
                "拿不准时宁可少一个过滤维（答一个更宽的问题，卡上看得见）")
    }

    @Test("长名吃短名：Tesco 与 Tesco Express 并存时，句里说的是哪家就是哪家")
    func longerKnownNameWins() {
        #expect(query("how much at Tesco Express last year", merchants: merchants).merchant == "Tesco Express")
        #expect(query("how much at Tesco last year", merchants: merchants).merchant == "Tesco")
    }

    @Test("名单为空时先验恒 nil；模型那一格非空时先验不参与（模型先、先验后）")
    func priorIsInertWithoutAListAndYieldsToTheModel() {
        #expect(query("这个月在 Tesco 花了多少").merchant == nil, "既有调用点零行为改动")
        #expect(query("这个月在 Tesco 花了多少", raw: ["merchant": "Tesco"], merchants: ["Costa"]).merchant == "Tesco")
    }

    @Test("弯撇号：账本里写 Nando's、句子里打的是 iOS 智能标点的 Nando’s ⇒ 照旧命中")
    func curlyApostropheStillMatches() {
        #expect(query("how much at Nando’s this month", merchants: ["Nando's"]).merchant == "Nando's")
    }

    @Test("金额短语不是店名（查 / 改共用判据）", arguments: [
        "超过 100 的账", "超过 500", "more than 50", "under 10", "100 以上的",
    ])
    func amountClauseIsNotAShop(candidate: String) {
        #expect(LedgerQueryRules.looksLikeAmountClause(candidate))
    }

    @Test("⛔ 反向哨兵：带数字 / 带介词的真店名不是金额短语", arguments: [
        "7-Eleven", "Nando's", "Costa", "3 Coins", "Overland",
    ])
    func shopsAreNotAmountClauses(candidate: String) {
        #expect(LedgerQueryRules.looksLikeAmountClause(candidate) == false)
    }

    // MARK: 繁体时段词（2026-09-22 U1）—— 碑在 `LedgerQueryRules.periodLookupText`

    @Test("繁体时段词查表前先繁 → 简折叠：T3 实测退化句「上個月花了多少錢」回到 lastPeriod", arguments: [
        ("上個月花了多少錢", LedgerQueryPeriod.lastPeriod),   // qz-total-trad-lastmonth：折叠前落默认 thisPeriod
        ("這個月花了多少", .thisPeriod),                       // qz-total-trad-month 同族
        ("把上週所有 Tesco 改成日用", .lastWeek),
        ("去年花了多少", .lastYear),                           // 「去年」繁简同形：折叠恒等
        ("上個自然月花了多少", .lastCalendarMonth),
        ("有史以來一共花了多少", .allTime),
        ("這個月比上個月多花了多少", .thisPeriod),             // 折叠后参照从句「比上个月」照旧被剪（差额只信先验）
    ])
    func traditionalPeriodWordsHitTheTable(text: String, expected: LedgerQueryPeriod) {
        #expect(LedgerQueryRules.mentionsPeriodWord(text), "折叠后句里有时段词")
        #expect(query(text, raw: ["period": "last12Months"]).period == expected,
                "先验命中 ⇒ 模型那一格（故意给错）压不过")
    }

    @Test("简体句折叠前后同一个归一化文本（折叠在简体时段句上是恒等）", arguments: [
        "上个月花了多少钱", "这个月花了多少", "把上周所有 Tesco 改成日用", "去年花了多少",
        "这个月比上个月多花了多少", "上上周花了多少", "how much did I spend last wk",
    ])
    func simplifiedSentencesAreUnchangedByTheFold(text: String) {
        #expect(LedgerQueryRules.periodLookupText(text) == AssistantRouterRules.normalize(text))
    }

    @Test("时段词表逐条恒等：折叠不会把任何一条简体 / 六语词条改坏（⛔ 别往表里抄繁体词）")
    func periodTablesAreFixedPointsOfTheFold() {
        var markers: [String] = LedgerQueryRules.periodDecoyClauses
            + LedgerQueryRules.deltaBaselineClauses + LedgerQueryRules.lastMonthWords
        for entry in LedgerQueryRules.periodMarkers { markers += entry.markers }
        #expect(!markers.isEmpty)
        for marker in markers {
            #expect(LedgerQueryRules.periodLookupText(marker) == AssistantRouterRules.normalize(marker),
                    "「\(marker)」被折叠改动了")
        }
    }

    /// ⭐ B069 cc-07（2026-10-13）：繁体时段说法在查这边与简体同句同一个落点 —— `.unsupportedPeriod`。
    /// 修前（2cc6bc70）这四句一句都不拒：「上上週」走 `resolve` 的诱饵闸落默认本期、其余三句直接答本期合计。
    @Test("繁体诱饵 / 滚动天窗（上上週 / 上上個星期 / 這幾天 / 最近兩週）在查这边落 unsupportedPeriod，与简体同句同一个落点")
    func traditionalUnsupportedPeriodsAreRefused() {
        for (traditional, simplified) in [("上上週花了多少", "上上周花了多少"),
                                          ("上上個星期吃飯花了多少錢", "上上个星期吃饭花了多少钱"),
                                          ("這幾天打車花了多少", "这几天打车花了多少"),
                                          ("最近兩週花了多少", "最近两周花了多少")] {
            #expect(LedgerQueryRules.refusal(for: simplified) == .unsupportedPeriod, "简体「\(simplified)」前提变了")
            #expect(LedgerQueryRules.refusal(for: traditional) == .unsupportedPeriod,
                    "繁体「\(traditional)」没落 unsupportedPeriod")
        }
        // 第二道闸照旧：`resolve` 被直接调时（不经 `refusal(for:)`），繁体诱饵仍不拿模型那格。
        let text = "上上週花了多少"
        #expect(LedgerQueryRules.mentionsPeriodDecoy(text))
        #expect(LedgerQueryRules.periodPrior(text) == nil, "诱饵剪掉之后落空")
        #expect(query(text, raw: ["period": "lastPeriod"]).period == .thisPeriod)
        // 析取、不换串：繁体里**词表认得**的时段照旧不拒（折叠不许把正常问句判成做不到）。
        for normal in ["上個月打車花了多少", "這個月吃飯花了多少", "上週吃飯花了多少"] {
            #expect(LedgerQueryRules.refusal(for: normal) == nil, "「\(normal)」被拒了")
        }
    }

    /// cc-07 的前提：`.unsupportedPeriod` 那一族**每条标记都是折叠的不动点** —— 否则「原文 ∨ 折叠串」
    /// 那一路会让某条简体标记在折叠串上对不上（同 `periodTablesAreFixedPointsOfTheFold` 的口径）。
    @Test("unsupportedPeriod 的每条标记都是繁→简折叠的不动点")
    func unsupportedPeriodMarkersAreFixedPointsOfTheFold() {
        let markers = LedgerQueryRules.refusalMarkers.filter { $0.refusal == .unsupportedPeriod }.flatMap(\.markers)
        #expect(!markers.isEmpty)
        for marker in markers {
            #expect(LedgerQueryRules.periodLookupText(marker) == AssistantRouterRules.normalize(marker),
                    "「\(marker)」被折叠改动了")
        }
    }
}
