//
//  AiAuditSentenceTests.swift
//  financeTests
//
//  2026-09-06 AI 接口审计批 · 「记」那一跳**代码侧**修复的读者。
//  每条修法一条会红的读者 + 一条反向哨兵（失败方向：宁可误拒 / 少读一格，⛔ 不许多写一个数 /
//  猜反一个布尔）。⛔ **零 `import FoundationModels`** —— 判据全在 `LedgerSentenceRules` 的纯函数上。
//  修法与理由见 `docs/ai-audit-2026-09-06/fix-sentence.md`（仓内副本，与 scratchpad 原件逐字相同、只多文首一段现状注）。
//

import Testing
import Foundation
@testable import finance

// MARK: - ① 英文分摊说法

@Suite("AI 审计 · 记账句 · ① 英文分摊说法")
struct AiAuditSentenceSplitTests {

    @Test("过去时 / 口语分摊说法打上共享标（went dutch / halves / 50-50 / each paid half / N ways）")
    func englishSplitPhrases() {
        #expect(LedgerSentenceRules.splitPolarity("Pizza 30, went dutch") == true)
        #expect(LedgerSentenceRules.splitPolarity("Went halves with Tom on the takeaway, 26 quid") == true)
        #expect(LedgerSentenceRules.splitPolarity("Bought the groceries at Asda £64 and halved it with my flatmate") == true)
        #expect(LedgerSentenceRules.splitPolarity("went 50/50 with Anna on the Uber, £18") == true)
        #expect(LedgerSentenceRules.splitPolarity("Taxi 20 quid, 50-50 with Anna") == true)
        #expect(LedgerSentenceRules.splitPolarity("Pizza Express £40, we each paid half") == true)
        #expect(LedgerSentenceRules.splitPolarity("Split 3 ways with Tom and Anna, £90 Dishoom") == true)
        #expect(LedgerSentenceRules.splitPolarity("Curry 45, split three ways") == true)
        #expect(LedgerSentenceRules.splitPolarity("Splitting the £120 hotel with Sam") == true)
        #expect(LedgerSentenceRules.splitPolarity("paid for both of us at Zizzi £70, Anna will pay me back her half") == true)
        #expect(LedgerSentenceRules.splitPolarity("4 of us split it 80") == true)
        // 中文同批对称
        #expect(LedgerSentenceRules.splitPolarity("麻辣烫 88 各付一半") == true)
        #expect(LedgerSentenceRules.splitPolarity("火锅 200 一人一半") == true)
    }

    @Test("句尾裸 split 只在自成小句时算数；否定紧邻时翻方向")
    func bareSplitClauseEnd() {
        #expect(LedgerSentenceRules.splitPolarity("Sushi 55, split") == true)
        #expect(LedgerSentenceRules.mentionsSplit("Sushi 55, split."))
        #expect(LedgerSentenceRules.splitPolarity("Sushi 55, not split") == false)
        #expect(!LedgerSentenceRules.mentionsSplit("Sushi 55, split the difference"))
        #expect(!LedgerSentenceRules.mentionsSplit("split second decision, Amazon 30"))
    }

    @Test("反向哨兵：Dutch Bros / 2 halves / 150/50 / AA membership / split it over 不是分摊")
    func splitSentinels() {
        #expect(LedgerSentenceRules.splitPolarity("Dutch Bros coffee 5") == nil)
        #expect(LedgerSentenceRules.splitPolarity("2 halves of Guinness 7") == nil)
        #expect(LedgerSentenceRules.splitPolarity("bus 150/50 route card 20") == nil)
        #expect(LedgerSentenceRules.splitPolarity("AA membership renewal £89") == nil)
        #expect(LedgerSentenceRules.splitPolarity("split it over 3 months, sofa 600") == nil)
    }
}

// MARK: - ② 金额写法（只在句子链路上读，表单口径 `AmountFieldText.parse` 不动）

@Suite("AI 审计 · 记账句 · ② 金额写法")
struct AiAuditSentenceAmountTests {

    @Test("千分位 / k / 万 / 千 / 块5 / 便士 / 中文数词")
    func amountFormats() {
        #expect(LedgerSentenceRules.amountValue("1,200") == 1200)
        #expect(LedgerSentenceRules.amountValue("1,234,567.50") == 1234567.5)
        #expect(LedgerSentenceRules.amountValue("1.2k") == 1200)
        #expect(LedgerSentenceRules.amountValue("2k") == 2000)
        #expect(LedgerSentenceRules.amountValue("15万") == 150000)
        #expect(LedgerSentenceRules.amountValue("1万5") == 15000)
        #expect(LedgerSentenceRules.amountValue("1 万 2") == 12000)
        #expect(LedgerSentenceRules.amountValue("3千") == 3000)
        #expect(LedgerSentenceRules.amountValue("1千5") == 1500)
        #expect(LedgerSentenceRules.amountValue("5块5") == 5.5)
        #expect(LedgerSentenceRules.amountValue("32块5") == 32.5)
        #expect(LedgerSentenceRules.amountValue("30p") == 0.3)
        #expect(LedgerSentenceRules.amountValue("一百块") == 100)
        #expect(LedgerSentenceRules.amountValue("两百五") == 250)
        #expect(LedgerSentenceRules.amountValue("十块五") == 10.5)
        #expect(LedgerSentenceRules.amountValue("一千二") == 1200)
        #expect(LedgerSentenceRules.amountValue("两万三千") == 23000)
        #expect(LedgerSentenceRules.amountValue("两百零五") == 205)
    }

    @Test("整句：token 原样、值读对、只有一个候选（草稿不再落 1.2 / multipleAmounts）")
    func amountInSentence() {
        let draft = LedgerSentenceRules.resolve(utterance: "买了台电脑 1,200 块", raw: [:], homeCurrency: "CNY")
        #expect(draft.amount == 1200)
        #expect(draft.amountToken == "1,200")
        #expect(draft.amountCandidateCount == 1)
        #expect(LedgerSentenceRules.resolve(utterance: "£1,200 rent", raw: [:], homeCurrency: "GBP").amount == 1200)
        #expect(LedgerSentenceRules.resolve(utterance: "1.2k on flights", raw: [:], homeCurrency: "GBP").amount == 1200)
        #expect(LedgerSentenceRules.resolve(utterance: "买了个包 1万5", raw: [:], homeCurrency: "CNY").amount == 15000)
        #expect(LedgerSentenceRules.resolve(utterance: "包子 5块5", raw: [:], homeCurrency: "CNY").amount == 5.5)
        #expect(LedgerSentenceRules.resolve(utterance: "奶茶 十块五", raw: [:], homeCurrency: "CNY").amount == 10.5)
        #expect(LedgerSentenceRules.resolve(utterance: "星巴克一百块", raw: [:], homeCurrency: "CNY").amount == 100)
        #expect(LedgerSentenceRules.resolve(utterance: "Freddo 30p", raw: [:], homeCurrency: "GBP").amount == 0.3)
    }

    @Test("反向哨兵：表单口径不动、逗号小数照旧、点号千分位不猜、kg / km / pcs / steps 不是钱")
    func amountSentinels() {
        #expect(AmountFieldText.parse("1,200") == 1.2)
        #expect(LedgerSentenceRules.amountTokens(in: "Tesco 12,40 €") == ["12,40"])
        #expect(LedgerSentenceRules.amountValue("12,40") == 12.4)
        #expect(LedgerSentenceRules.amountValue("1.200") == 1.2)
        #expect(LedgerSentenceRules.amountTokens(in: "2kg rice 3.50") == ["3.50"])
        #expect(LedgerSentenceRules.amountTokens(in: "walked 10000 steps").isEmpty)
        #expect(LedgerSentenceRules.amountTokens(in: "30pcs screws 4") == ["4"])
        #expect(LedgerSentenceRules.amountTokens(in: "跑了三千米").isEmpty)
        #expect(LedgerSentenceRules.amountTokens(in: "上了十次课 300") == ["300"])
        #expect(LedgerSentenceRules.amountTokens(in: "第三笔 星巴克 32") == ["32"])
        #expect(LedgerSentenceRules.amountValue("abc") == nil)
        // 约数不是数；钱单位后面接着汉字时它是量词 / 店名的一部分
        #expect(LedgerSentenceRules.amountTokens(in: "今天买了两罐奶粉六百多").isEmpty)
        #expect(LedgerSentenceRules.amountTokens(in: "口袋这一块不要了").isEmpty)
        #expect(LedgerSentenceRules.amountTokens(in: "买了两块蛋糕 20") == ["20"])
        #expect(LedgerSentenceRules.amountTokens(in: "十元店买了点东西 20") == ["20"])
        #expect(LedgerSentenceRules.amountValue("一块钱") == 1)
        #expect(LedgerSentenceRules.amountValue("一百块钱") == 100)
    }

    @Test("商户候选是金额 token 的一段（「一百块」里的「百块」）→ 不是店名")
    func merchantInsideAmountToken() {
        #expect(LedgerSentenceRules.sanitizedMerchant("百块", in: "星巴克一百块", amountTokens: ["一百块"]) == nil)
        #expect(LedgerSentenceRules.sanitizedMerchant("星巴克", in: "星巴克一百块", amountTokens: ["一百块"]) == "星巴克")
    }
}

// MARK: - ③ 第二个数不是钱

@Suite("AI 审计 · 记账句 · ③ 第二个数不是钱")
struct AiAuditSentenceCountTests {

    @Test("量词 / of us / ways / pints / pm / 份子 / 中文数词量词")
    func countsAreNotMoney() {
        #expect(LedgerSentenceRules.amountTokens(in: "吃了 2 碗面 30 块") == ["30"])
        #expect(LedgerSentenceRules.amountTokens(in: "4 of us split it 80") == ["80"])
        #expect(LedgerSentenceRules.amountTokens(in: "Split 3 ways with Tom and Anna, £90 Dishoom") == ["90"])
        #expect(LedgerSentenceRules.amountTokens(in: "2 pints 9.40") == ["9.40"])
        #expect(LedgerSentenceRules.amountTokens(in: "3 coffees 9.60") == ["9.60"])
        #expect(LedgerSentenceRules.amountTokens(in: "coffee at 3pm 4.50") == ["4.50"])
        #expect(LedgerSentenceRules.amountTokens(in: "3 个人 200") == ["200"])
        #expect(LedgerSentenceRules.amountTokens(in: "两杯咖啡 30") == ["30"])
        #expect(LedgerSentenceRules.amountTokens(in: "随了 800 份子") == ["800"])
    }

    @Test("反向哨兵：复数名词启发式只认「小整数 + 复数词 + 长得像钱的第二个数」，其余照旧两笔被拒")
    func countSentinels() {
        #expect(LedgerSentenceRules.amountTokens(in: "2 Pizzas 30").count == 2)
        #expect(LedgerSentenceRules.amountTokens(in: "£3 coffees 9.40").count == 2)
        // ⚠️ 30 > 20 ⇒ 启发式不碰（⛔ 别改成 lessons/classes：那是 W1 次数量词，30 本来就不是钱）。
        #expect(LedgerSentenceRules.amountTokens(in: "30 sandwiches 4.50").count == 2)
        #expect(LedgerSentenceRules.amountTokens(in: "paid 40 way more than the 30 quoted").count == 2)
        #expect(LedgerSentenceRules.amountTokens(in: "花了 30 听课") == ["30"])
        // 单价 × 件数是在案裁定（不算总价）：启发式不碰，照旧两笔被拒
        #expect(LedgerSentenceRules.amountTokens(in: "3 coffees at 3.20 each").count == 2)
        // ⭐ B069 cc-09（2026-10-13）：中文侧与英文对齐 —— 件数被量词挡掉、「每 + 同一个量词」后面又**紧跟着钱**时
        //   件数留成候选 ⇒ 两个数 ⇒ `.multipleAmounts`（修前「3」被「杯」挡掉、只剩单价 5，卡上把单价当总价印；
        //   语料 le-zh-unit-price）。⛔ 永远不印单价、也不替用户乘出总价。
        //   第二稿：系词（都是 / 要 / 只要 / 大概…）、币种符号、件数写在后面、数词单价都算同一个形状。
        for sentence in ["3 杯咖啡每杯 5 块", "3 杯咖啡 每杯 5 块", "三杯咖啡每杯五块", "买了 2 斤苹果每斤 8 块",
                         "3 个汉堡每个 12", "3 杯咖啡每杯都是 5 块", "3 杯咖啡每杯要 5 块", "3 杯咖啡，每杯 £3.20",
                         "每杯 5 块，买了 3 杯", "用了 30 度电，每度 0.6 元"] {
            if LedgerSentenceRules.amountTokens(in: sentence).count != 2 {
                Issue.record("「\(sentence)」：件数没留成候选 —— \(LedgerSentenceRules.amountTokens(in: sentence))")
            }
        }
        let unitPrice = LedgerSentenceRules.resolve(utterance: "3 杯咖啡 每杯 5 块", raw: [:],
                                                    categories: ["餐饮"], homeCurrency: "CNY")
        #expect(LedgerSentenceRules.unsupported(unitPrice) == .multipleAmounts)
    }

    @Test("cc-09 只认「件数 + 每 + 同一个东西的量词 + 钱」：人均 / 周期 / 每一 / 没有「每」照旧")
    func unitPriceShapeStaysNarrow() {
        #expect(LedgerSentenceRules.amountTokens(in: "两杯咖啡 30") == ["30"])
        #expect(LedgerSentenceRules.amountTokens(in: "吃了 2 碗面 30 块").count == 1)
        #expect(LedgerSentenceRules.amountTokens(in: "和同事一起喝茶 每人 45 aa") == ["45"])
        #expect(LedgerSentenceRules.amountTokens(in: "每个月 15 号房租 6500") == ["6500"])
        #expect(LedgerSentenceRules.amountTokens(in: "3 个人吃饭每个人 50") == ["50"])
        #expect(LedgerSentenceRules.amountTokens(in: "咖啡每一杯 5 块").count == 1)
    }

    /// ⭐ 第二稿收窄的会红读者（第一稿审查退回点名的四句）：「每 X」后面**不是钱**，或件数其实是人数 ⇒ 那一句只有一个金额，
    /// 记一笔、金额就是用户说的那个总数（第一稿把它们拒成两个数；「3 盒牛奶」那句在 2f05dfef 上就把 250 读成第二个金额，
    /// 要「毫升」进量词表才记得成一笔）。
    @Test("cc-09 第二稿：「每 X」后面不跟钱、件数后接人 / 位 ⇒ 照旧记一笔", arguments: [
        ("点了一份套餐 35，每份送一杯饮料", 35.0),
        ("买了 3 杯咖啡 45，每杯都加了燕麦奶", 45.0),
        ("2 个人吃饭每个 50", 50.0),
        ("3 盒牛奶 30，每盒 250 毫升", 30.0),
        ("买了 2 件衣服 300，每件都打了折", 300.0),
        ("2 位朋友吃饭 每位 80", 80.0),
    ])
    func eachWithoutAPriceIsNotAUnitPrice(_ text: String, _ amount: Double) {
        let tokens = LedgerSentenceRules.amountTokens(in: text)
        if tokens.count != 1 {
            Issue.record("「\(text)」：读出 \(tokens.count) 个金额 \(tokens) —— 应当只有一个")
        }
        let sentence = LedgerSentenceRules.resolve(utterance: text, raw: [:], categories: ["餐饮"], homeCurrency: "CNY")
        // 2026-10-31 v30：用户决定「记每人那一份」先请求确认金额、不猜总价或个人份额（codex-takeover-2026-10-22/README.md「本会话已确认的口径」；assistant-2 `8931ff84`）——
        //   「每个 / 每位 + 钱」的每人数不当这一笔的金额，问一句（话术「确认这一笔要记的金额后，请连同币种重新输入」）。
        if ["2 个人吃饭每个 50", "2 位朋友吃饭 每位 80"].contains(text) {
            #expect(LedgerSentenceRules.unsupported(sentence) == .multipleAmounts)
            #expect(sentence.amount == nil)
            #expect(sentence.quotesUnitPrice)
            #expect(!sentence.canConfirm)
            return
        }
        #expect(LedgerSentenceRules.unsupported(sentence) == nil)
        #expect(sentence.amount == amount)
    }

    /// 「毫升」= 英文半边早收的 `ml`（第二稿）；⛔ 裸「升 / 克」不进数码那张表（「30 升级会员」「30 克朗」）。
    @Test("「毫升」不是钱；「升级 / 克朗」里的数照旧是钱")
    func millilitresAreNotMoney() {
        #expect(LedgerSentenceRules.amountTokens(in: "买了 500 毫升的牛奶 12") == ["12"])
        #expect(LedgerSentenceRules.amountTokens(in: "花了 30 升级会员") == ["30"])
        #expect(LedgerSentenceRules.tailStartsWithQuantifier("毫升"))
        #expect(!LedgerSentenceRules.tailStartsWithQuantifier("升级会员"))
        #expect(!LedgerSentenceRules.tailStartsWithQuantifier("克朗"))
    }

    /// ⭐ 2026-10-15 assistant-fixes 第七稿（N-A9，只做减法）：cc-09 的中文人称 / 同伴名词「人数豁免」**整体移除** ⇒
    /// 「N 个朋友 / 同事 … 每个 X」「我们 / 咱们 / 大家 N 个每个 X」回到 025c7141 的**问一句**（人数留成第二个候选 ⇒ `.multipleAmounts`），
    /// 第三至六稿把它们读成每人那一份、只记 X。
    /// 前 25 句是第三至六稿钉成「记每人那一份」的那一组（改钉问一句）；其后是审查 N-A9 点名的中文同族
    /// （「我们 3 个吃了几个汉堡每个 12」那一族、第三 / 四稿登记在案的请客说法在名单外 / 在人数后面）与本稿自造的同类，
    /// 只收「025c7141 问一句、第六稿记一个数、第七稿问一句」的句子（零模型三棵树逐句：
    /// `docs/validation/release-followup-2026-10-11/assistant-fixes-r7/logs/zm/r7-review-cx.zh.*.tsv`、`r7-own.zh.*.tsv`）。
    /// ⚠️ 上架后 B097 若重做「记每人那一份」，这条会红 —— 先读 `assistant-fixes-r7/README.md` 的 B097 候选那一节（为什么靠词表认件数的豁免会漏族）。
    @Test("第七稿：中文同伴 / 人称 + 每个 X ⇒ 问一句（人数豁免已整体移除）", arguments: [
        "2 个朋友吃饭每个 50", "3 个同事每个 30", "我们 3 个每个 30",
        "我和 2 个同学吃饭每个 35", "3 个室友每个 120", "咱们 4 个每个 25",
        "和 3 个同事吃饭每个 30", "3 个朋友 每个 50 块 AA", "我们三个每个三十块",
        "我们 3 个，每个 30", "我们 3 个吃饭每个 30", "咱们 4 个 AA 每个 25",
        "大家 5 个一起聚餐每个 80", "3 个同事们每个 30", "2 个朋友吃饭每个 50，挺好吃的",
        "我们 3 个打车每个 15", "咱们 4 个唱K每个 60", "我们 3 个看电影每个 45",
        "2 个朋友一起吃饭每个 50", "3 个同事聚餐每个 80", "2 个闺蜜逛街每个 100",
        "2 个朋友吃饭，每个 50", "3 个朋友喝酒每个 40", "2 个同学去看电影每个 45",
        "3 个同事打车每个 15", "2 个朋友吃饭点了几个菜每个 50", "和 2 个朋友吃饭点了好几个菜每个 50",
        "2 个朋友一起吃了几个汉堡每个 12", "我们 3 个吃了一些串每个 5 块", "我们 3 个吃了好多串每个 5 块",
        "2 个朋友吃了很多个包子每个 3 块", "和 3 个同事吃饭点了几个菜，每个 40", "2 个同事喝了几个椰子每个 15",
        "大家 4 个一起买了几个西瓜每个 20", "我们 3 个吃了几个汉堡每个 12", "2 个朋友去看电影买了几个爆米花每个 30",
        "2 个朋友去吃火锅点了几个锅每个 80", "2 个朋友和我吃了好几个菠萝包每个 8 块", "我们两个吃了几个汉堡每个十二块",
        "我们 3 个吃了十几个包子每个 3 块", "我买单，2 个朋友每个 50", "我做了东 3 个同事每个 50",
        "3 个同事每个 20 的奶茶我付的", "我们 3 个吃了汉堡每个 12", "2 个朋友吃了包子每个 3 块",
        "我请客，2 个朋友每个 50", "我付的钱，3 个同事每个 30", "和 2 个同事吃了 3-4 个菜每个 40",
        "我们 3 个吃了两三个菜每个 50", "我请客 2 个朋友每个 50",
    ])
    func peerHeadcountEachAsks(_ text: String) {
        let tokens = LedgerSentenceRules.amountTokens(in: text)
        if tokens.count < 2 {
            Issue.record("「\(text)」：读出 \(tokens.count) 个金额 \(tokens) —— 人数应当照旧留成候选（问一句）")
        }
        let sentence = LedgerSentenceRules.resolve(utterance: text, raw: [:], categories: ["餐饮"], homeCurrency: "CNY")
        #expect(LedgerSentenceRules.unsupported(sentence) == .multipleAmounts)
        #expect(sentence.amount == nil)
    }

    /// ⛔ 反向哨兵（第三稿起）：请客 / 替人买（请 / 给 / 帮 …）、花钱的对象（孩子 / 大人）、不含说话人的人称（他们）、东西的件数
    /// ⇒ 「每个」是人头单价或件价，件数照旧留成第二个候选 ⇒ multipleAmounts（问一句，⛔ 不把单价当总价）。与 025c7141 相同。
    /// ⚠️ 第七稿：「请 2 个人吃饭每个 50」移进 `secondDraftPeerExemptionPinned`（025c7141 的「人 / 位」豁免照旧记 50，第七稿不动）。
    @Test("反向哨兵：请客 / 花钱的对象 / 他们 / 东西的件数照旧两个数", arguments: [
        "请 2 个朋友吃饭每个 50", "给 3 个同事买奶茶每个 20", "请了 3 个同事喝奶茶每个 20",
        "我包了 2 个朋友的饭每个 50", "招待 3 个同事每个 100", "他们 2 个每个 40",
        "家里 3 个孩子每个 200 零花钱", "3 个大人每个 100 门票", "3 个汉堡每个 12",
        "3 杯咖啡 每杯 5 块",
    ])
    func nonPeerOrTreatKeepsTheCount(_ text: String) {
        let tokens = LedgerSentenceRules.amountTokens(in: text)
        if tokens.count != 2 {
            Issue.record("「\(text)」：读出 \(tokens.count) 个金额 \(tokens) —— 件数应当照旧留成第二个候选")
        }
        let sentence = LedgerSentenceRules.resolve(utterance: text, raw: [:], categories: ["餐饮"], homeCurrency: "CNY")
        #expect(LedgerSentenceRules.unsupported(sentence) == .multipleAmounts)
    }

    /// ⭐ 第七稿（N-A9）：五语「同伴人数 + 每人说法 ⇒ 记每人那一份」豁免（第三至六稿）**整体移除** ⇒ 这些句子回到 025c7141 的
    /// **问一句**（同伴人数与价钱两个数都在 ⇒ `.multipleAmounts`）。前 34 句是第三至六稿的豁免读者
    /// （记每人那一份 / 三样缺一样 / 阴性说法配阳性同伴）合并改钉；其后是审查 N-A9 点名的反例族（乘号「x4」、区间「2-3」、classes / lessons、
    /// many / lots of / viele / muchos、twice / zweimal、一打 / 几十个、光秃秃的复数名词）与本稿自造的同类（x2、thrice、每周、quid / euros、
    /// per head …），只收「025c7141 问一句、第六稿记一个数、第七稿问一句」的句子（零模型三棵树逐句：
    /// `docs/validation/release-followup-2026-10-11/assistant-fixes-r7/logs/zm/r7-review-cx.intl.*.tsv`、`r7-own.intl.*.tsv`）。
    /// ⚠️ 上架后 B097 若重做「记每人那一份」，这条会红（理由同 `peerHeadcountEachAsks`）。
    @Test("第七稿：五语同伴人数 + 每人说法 ⇒ 问一句（人数豁免已整体移除）", arguments: [
        "dinner with 2 friends £50 each", "lunch w/ 3 colleagues £12 per person",
        "dîner avec 2 amis 50 € par personne", "Abendessen mit 2 Freunden 50 € pro Person",
        "cena con 2 amigos 50 € cada uno", "jantar com 2 amigos 50 € por pessoa",
        "dinner with 2 friends £50 each, starters and mains", "dinner with 2 friends once a month £50 each",
        "treated 2 friends £25 per person", "2 friends £50 each",
        "dinner with 2 kids £10 each", "Abendessen mit 2 Freunden je 50 €",
        "3 coffees at 3.20 each", "cervezas con 2 amigos 3 € cada una",
        "unas cervezas con 2 amigos 3 € cada una", "cervejas com 2 amigos 3 € cada uma",
        "umas cervejas com 2 amigos 3 € cada uma", "bières avec 2 amis 5 € chacune",
        "des bières avec 2 amis 5 € chacune", "pintes avec 2 potes 6 € chacune",
        "cañas con 3 compañeros 2 € cada una", "cervezas con 2 colegas 3 € cada una",
        "cena con 2 amigos 50 € cada una", "dîner avec 2 collègues 50 € chacune",
        "Abendessen mit 2 Freunden jeweils 50,00 €", "Mittagessen mit 3 Kollegen 12 € pro Person",
        "almuerzo con 3 compañeros 12 € por persona", "almoço com 3 colegas 12 € por pessoa",
        "déjeuner avec 3 collègues 12 € par personne", "cena con 2 amigas 50 € cada una",
        "jantar com 2 amigas 50 € cada uma", "dîner avec 2 amies 50 € chacune",
        "almoço com 3 companheiras 12 € cada uma", "dinner with 2 friends once again £50 each",
        "pints x4 with 2 mates £4.50 each", "beers x4 with 2 mates £4.50 each",
        "pints ×4 with 2 mates £4.50 each", "pints x 4 with 2 mates £4.50 each",
        "Bier x4 mit 2 Freunden jeweils 4 €", "cervezas x4 con 2 amigos 3 € cada uno",
        "2-3 beers with 3 mates £5 each", "3-4 Bier mit 2 Freunden jeweils 4 €",
        "3 classes with 2 friends £15 each", "4 lessons with 2 mates £20 each",
        "went 3 classes with 2 friends £15 each", "1 class with 3 friends £15 each",
        "twice with 2 mates £10 each", "went bowling twice with 2 mates £10 each",
        "Kino zweimal mit 2 Freunden jeweils 10 €", "zweimal Kino mit 2 Freunden jeweils 10 €",
        "dreimal Bowling mit 2 Freunden jeweils 8 €", "many pints with 2 mates £4.50 each",
        "lots of pints with 2 mates £4.50 each", "loads of beers with 2 mates £4.50 each",
        "a lot of beers with 2 mates £4.50 each", "a bunch of tacos with 2 mates £2 each",
        "plenty of beers with 2 mates £4 each", "viele Bier mit 2 Freunden jeweils 4 €",
        "etliche Bier mit 2 Freunden jeweils 4 €", "muchos tacos con 2 amigos 2 € cada uno",
        "unos cuantos tacos con 2 amigos 2 € cada uno", "bastantes tacos con 2 amigos 2 € cada uno",
        "un montón de tacos con 2 amigos 2 € cada uno", "muitos pastéis com 2 amigos 2 € cada um",
        "uns quantos pastéis com 2 amigos 2 € cada um", "beaucoup de cafés avec 2 amis 2 € chacun",
        "plein de cafés avec 2 amis 2 € chacun", "pas mal de verres avec 2 amis 5 € chacun",
        "beers x3 with 2 mates £5 each", "x3 beers with 2 mates £5 each",
        "cocktails ×4 with 3 friends £8 each", "cafés x3 avec 2 amis 2 € chacun",
        "tacos x6 con 2 amigos 2 € cada uno", "pastéis x6 com 2 amigos 2 € cada um",
        "3-4 cocktails with 2 friends £8 each", "2-3 cafés avec 2 amis 2 € chacun",
        "5-6 tacos con 2 amigos 2 € cada uno", "5-6 pastéis com 2 amigos 2 € cada um",
        "yoga 3 classes with 2 friends £12 each", "twice with 3 friends £12 each",
        "Bowling dreimal mit 2 Freunden jeweils 8 €", "plenty of wings with 2 mates £1 each",
        "a handful of shots with 3 mates £3 each", "multiple rounds with 3 mates £12 each",
        "zig Bier mit 2 Freunden jeweils 4 €", "une quinzaine de cafés avec 2 amis 2 € chacun",
        "une trentaine de macarons avec 2 amis 1 € chacun", "un centenar de tacos con 2 amigos 1 € cada uno",
        "una veintena de tacos con 2 amigos 1 € cada uno", "uma centena de pastéis com 2 amigos 1 € cada um",
        "uma vintena de pastéis com 2 amigos 1 € cada um", "some drinks with 2 friends £15 each",
        "unos tacos con 2 amigos 2 € cada uno", "un par de tacos con 2 amigos 2 € cada uno",
        "pints (x4) with 2 mates £4.50 each", "cervezas (x3) con 2 amigos 3 € cada uno",
        "cafés x2 avec 3 amis 2 € chacun", "thrice with 2 mates £10 each",
        "went climbing every Sunday with 2 mates £10 each", "repeatedly with 2 friends £10 each",
        "most weekends with 3 mates £15 each", "chaque semaine avec 2 amis 10 € chacun",
        "jede Woche mit 2 Freunden jeweils 10 €", "cada semana con 2 amigos 10 € cada uno",
        "toda semana com 2 amigos 10 € cada um", "dinner with 2 friends 50 quid each",
        "cena con 2 amigos 50 euros cada uno", "dîner avec 2 amis 50 euros chacun",
        "dinner with 2 friends £50 per head",
    ])
    func latinPerPersonShareAsks(_ text: String) {
        let candidates = LedgerSentenceRules.amountCandidates(in: text)
        if candidates.count < 2 {
            Issue.record("「\(text)」：读出 \(candidates.count) 个金额 \(candidates.map(\.token)) —— 人数应当照旧留成候选（问一句）")
        }
        let sentence = LedgerSentenceRules.resolve(utterance: text, raw: [:], categories: ["Eating Out"], homeCurrency: "GBP")
        #expect(LedgerSentenceRules.unsupported(sentence) == .multipleAmounts)
        #expect(sentence.amount == nil)
    }

    /// ⛔ 反向哨兵（第四稿起）· 中文：人称 + 东西的量词（杯 / 碗 / 份 / 张 / 瓶）、人称 + 个 + 东西名词、同伴名词 + 「的」（领属 / 关系从句）、
    /// 请客动词 + 「的」⇒ 照旧两个数（问一句），与 025c7141 相同。
    /// ⚠️ 第七稿：「N 个人」之后出现「的」的那几句（「我们 2 个人的饭每个 50」…）移进 `secondDraftPeerExemptionPinned` ——
    ///    025c7141 的「人 / 位」豁免照旧记每人那一份，第四 / 五稿曾让它们问一句，第七稿按派工整体移除后回到 025c7141。
    @Test("反向哨兵：人称 + 东西的件数 / 同伴名词 + 的 ⇒ 照旧两个数（⛔ 不印单价）", arguments: [
        "我们 3 杯咖啡每杯 5 块", "咱们 2 碗面每碗 15", "我们 3 个汉堡每个 12",
        "大家 4 份炸鸡每份 20", "3 个同事的奶茶每个 20", "买了 2 个朋友的礼物每个 100",
        "我们 3 杯奶茶每杯 18", "咱们 4 张电影票每张 45", "大家 2 瓶酒每瓶 60",
        "我们三杯咖啡每杯五块", "咱们两碗面每碗十五块", "我们 3 个蛋糕每个 25",
        "大家 5 个粽子每个 8 块", "咱们 3 个西瓜每个 20", "我们一共 3 份盒饭每份 22",
        "2 个朋友推荐的面包每个 8 块", "3 个同学的书每个 30", "我们 3 个吃的每个 20",
        "两个同事的奶茶每个二十块", "我请的 2 个朋友每个 50", "我带的 3 个同事每个 30",
    ])
    func thingCountsKeepTheCount(_ text: String) {
        let tokens = LedgerSentenceRules.amountTokens(in: text)
        if tokens.count != 2 {
            Issue.record("「\(text)」：读出 \(tokens.count) 个金额 \(tokens) —— 件数应当照旧留成第二个候选")
        }
        let sentence = LedgerSentenceRules.resolve(utterance: text, raw: [:], categories: ["餐饮"], homeCurrency: "CNY")
        #expect(LedgerSentenceRules.unsupported(sentence) == .multipleAmounts)
        #expect(sentence.amount == nil)
    }

    /// ⛔ 反向哨兵（第五稿起）：同伴名词后面**省了「的」**、紧跟一个东西名词 ⇒ 照旧两个数（问一句），与 025c7141 相同。
    @Test("反向哨兵：同伴名词 + 东西名词（省了「的」）⇒ 照旧两个数", arguments: [
        "买了 2 个朋友礼物每个 100", "3 个同事奶茶每个 20", "2 个同学蛋糕每个 50",
        "买了 2 个闺蜜挂件每个 30", "买了 3 个同学录每个 20", "2 个朋友生日礼物每个 100",
        "3 个室友水果每个 15", "3 个哥们烧烤每个 60", "2 个朋友火锅每个 80",
        "3 个同事午饭每个 30", "2 个朋友中午吃饭每个 50", "3 个同事们奶茶每个 20",
    ])
    func peerFollowedByAThingKeepsTheCount(_ text: String) {
        let tokens = LedgerSentenceRules.amountTokens(in: text)
        if tokens.count != 2 {
            Issue.record("「\(text)」：读出 \(tokens.count) 个金额 \(tokens) —— 件数应当照旧留成第二个候选")
        }
        let sentence = LedgerSentenceRules.resolve(utterance: text, raw: [:], categories: ["餐饮"], homeCurrency: "CNY")
        #expect(LedgerSentenceRules.unsupported(sentence) == .multipleAmounts)
        #expect(sentence.amount == nil)
    }

    /// ⚠️ **钉 025c7141 现状（⛔ 不是修）**：「人 / 位」紧跟在件数量词后面是第二稿起就有的人数豁免（`unitPriceCountMeasure`），
    /// 第七稿一个字没动 ⇒ 这 12 句照旧记每人那一份。代价（改前就有，登记 B097）：以「人 / 位」起头的东西名词
    /// （「买了 3 个人偶每个 20」「2 个位子每个 50」）被读成人数；请客（「请 2 个人吃饭每个 50」）与「N 个人的 + 东西」
    /// （「我们 2 个人的饭每个 50」）时那个数可能是人头价 / 件价。第三至五稿曾让后八句问一句，第七稿按派工整体移除 r3 起的人数豁免判据
    /// （含请客动词与「的」那两道）后回到 025c7141 的记一笔。哪天这一档改了，它会红，提醒去改 README 的 B097 那一行。
    /// ⭐ 2026-10-31 v30：这一档已经改了 —— 用户决定「记每人那一份」先请求确认金额、不猜总价或个人份额（codex-takeover-2026-10-22/README.md「本会话已确认的口径」；assistant-2 `8931ff84`）。
    ///   这 12 句（含「人偶 / 位子」这类被读成人数的东西名词）一律问一句：每人数 / 件价都不当这一笔的金额。
    @Test("「人 / 位」+ 每个 X：照用户决定先确认金额（第二稿的人数豁免不再记每人那一份）", arguments: [
        ("4 个人火锅每个 80", 80.0), ("2 个人中午吃饭每个 50", 50.0),
        ("买了 3 个人偶每个 20", 20.0), ("2 个位子每个 50", 50.0),
        ("请 2 个人吃饭每个 50", 50.0), ("我们 2 个人的饭每个 50", 50.0),
        ("2 个人的饭每个 50", 50.0), ("3 个人的午饭每个 30", 30.0),
        ("两个人的饭每个五十块", 50.0), ("我们 3 个人的电影票每个 45", 45.0),
        ("2 个人吃的火锅每个 80", 80.0), ("2 个人吃饭，真的很好吃，每个 50", 50.0),
    ] as [(String, Double)])
    func secondDraftPeerExemptionPinned(_ text: String, _ amount: Double) {
        let sentence = LedgerSentenceRules.resolve(utterance: text, raw: [:], categories: ["餐饮"], homeCurrency: "CNY")
        #expect(LedgerSentenceRules.unsupported(sentence) == .multipleAmounts)
        #expect(sentence.amount == nil, "每人数 / 件价不许落成这一笔的金额")
        #expect(sentence.quotesUnitPrice)
        #expect(!sentence.canConfirm)
    }

    /// ⛔ 反向哨兵（第四稿起）：句里另有一个**看不见的件数** —— 被东西的量词吃掉（3 pints / 2 tickets / 3 cups / 3 verres / 2 Stück /
    /// 3 vasos / 2 copos）或写成字（three / two / a couple of / trois / deux / zwei / dos / duas …）⇒ 两个数（问一句），与 025c7141 相同。
    /// 另钉 `hasLatinItemCount` 认得出这些件数写法（第七稿起它在生产里**休眠**，碑在 `LedgerSentenceRules.latinItemCountMeasures`；
    /// 钉住词表是为了上架后 B097 重做时不漂）。
    @Test("看不见的件数 + 「with N mates … each」⇒ 问一句；休眠词表认得出件数", arguments: [
        "3 pints with 2 mates £4.50 each", "2 tickets with 3 friends £15 each",
        "three pints with 2 mates £4.50 each", "3 cups of coffee with 2 colleagues £3.20 each",
        "3 pints with 2 mates £4.50 per person", "3 verres avec 2 amis 5 € chacun",
        "2 Stück Kuchen mit 3 Freunden jeweils 4 €", "3 vasos con 2 amigos 5 € cada uno",
        "2 copos com 3 amigos 5 € cada um", "three beers with 2 mates £4.50 each",
        "two pizzas with 3 friends £12 each", "a couple of pints with 2 mates £4.50 each",
        "trois verres avec 2 amis 5 € chacun", "deux bières avec 3 amis 5 € chacun",
        "zwei Bier mit 3 Freunden jeweils 4 €", "dos cervezas con 3 amigos 5 € cada uno",
        "duas cervejas com 3 amigos 5 € cada uma", "twelve wings with 2 mates £1 each",
        "fifteen shots with 3 friends £2 each", "douze huîtres avec 2 amis 2 € chacun",
        "dix-huit huîtres avec 2 amis 2 € chacun", "zwölf Bier mit 2 Freunden jeweils 3 €",
        "doce cervezas con 2 amigos 2 € cada uno", "doze cervejas com 2 amigos 2 € cada uma",
    ])
    func latinItemCountSentencesAsk(_ text: String) {
        #expect(LedgerSentenceRules.hasLatinItemCount(text))
        let candidates = LedgerSentenceRules.amountCandidates(in: text)
        if candidates.count != 2 {
            Issue.record("「\(text)」：读出 \(candidates.count) 个金额 \(candidates.map(\.token)) —— 人数应当照旧留成第二个候选")
        }
        let sentence = LedgerSentenceRules.resolve(utterance: text, raw: [:], categories: ["Eating Out"], homeCurrency: "GBP")
        #expect(LedgerSentenceRules.unsupported(sentence) == .multipleAmounts)
    }

    /// ⛔ 反向哨兵（第五稿起）：**时间 / 次数量词**也是看不见的件数（each / chacun / cada una 可以落在每晚 / 每天 / 每次上）⇒ 问一句，
    /// 与 025c7141 相同；另钉休眠词表认得出（同 `latinItemCountSentencesAsk`）。
    @Test("时间 / 次数量词 + 「with N mates … each」⇒ 问一句；休眠词表认得出件数", arguments: [
        "Airbnb 3 nights with 2 mates £80 each", "car hire 3 days with 2 mates £25 each",
        "hotel 3 noches con 2 amigos 80 € cada una", "dinner with 2 friends for 3 hours £50 each",
        "hotel 2 nights with 3 friends £60 each", "karaoke 2 hours with 3 mates £10 each",
        "gym 3 months with 2 mates £30 each", "4 sessions with 2 friends £15 each",
        "went 3 times with 2 mates £10 each", "boat hire 2 weeks with 3 friends £200 each",
        "cabin 1 night with 3 friends £40 each", "escape room 90 minutes with 3 mates £20 each",
        "Airbnb 3 nuits avec 2 amis 80 € chacun", "Hotel 3 Nächte mit 2 Freunden jeweils 80 €",
        "hotel 3 noites com 2 amigos 80 € cada um", "location 3 jours avec 2 amis 25 € chacun",
        "Auto 3 Tage mit 2 Freunden jeweils 25 €", "coche 3 días con 2 amigos 25 € cada uno",
        "carro 3 dias com 2 amigos 25 € cada um", "2 Stunden Karaoke mit 3 Freunden jeweils 10 €",
        "2 horas de karaoke con 3 amigos 10 € cada uno", "2 heures de karaoké avec 3 amis 10 € chacun",
        "3 fois avec 2 amis 10 € chacun", "3 veces con 2 amigos 10 € cada uno",
        "3 mal mit 2 Freunden jeweils 10 €", "3 vezes com 2 amigos 10 € cada um",
    ])
    func timeAndCountMeasureSentencesAsk(_ text: String) {
        #expect(LedgerSentenceRules.hasLatinItemCount(text))
        let candidates = LedgerSentenceRules.amountCandidates(in: text)
        if candidates.count != 2 {
            Issue.record("「\(text)」：读出 \(candidates.count) 个金额 \(candidates.map(\.token)) —— 人数应当照旧留成第二个候选")
        }
        let sentence = LedgerSentenceRules.resolve(utterance: text, raw: [:], categories: ["Eating Out"], homeCurrency: "GBP")
        #expect(LedgerSentenceRules.unsupported(sentence) == .multipleAmounts)
    }

    /// ⛔ 反向哨兵（第五稿起）：连字符写法的基数词（twenty-four / vingt-deux / thirty-six）、四语整十与西语 veinti- 单词 ⇒ 问一句，
    /// 与 025c7141 相同；另钉休眠词表认得出（同 `latinItemCountSentencesAsk`）。
    @Test("连字符基数词 / 四语整十 ⇒ 问一句；休眠词表认得出件数", arguments: [
        "twenty-four wings with 2 mates £1 each", "vingt-deux huîtres avec 2 amis 2 € chacun",
        "thirty-six shots with 3 friends £2 each", "trente huîtres avec 2 amis 2 € chacun",
        "veintiún cervezas con 2 amigos 2 € cada uno", "veintidós cervezas con 2 amigos 2 € cada uno",
        "trinta cervejas com 2 amigos 2 € cada uma", "vingt et une huîtres avec 2 amis 2 € chacun",
    ])
    func hyphenatedAndTensNumberWordSentencesAsk(_ text: String) {
        #expect(LedgerSentenceRules.hasLatinItemCount(text))
        let candidates = LedgerSentenceRules.amountCandidates(in: text)
        if candidates.count != 2 {
            Issue.record("「\(text)」：读出 \(candidates.count) 个金额 \(candidates.map(\.token)) —— 人数应当照旧留成第二个候选")
        }
    }

    /// ⭐ 第七稿（N-A9）改钉：日期说法（3 days ago / il y a 3 jours / hace 3 días，`resolve` 扫金额之前被 `dayPrior` 剪掉）、度量（2 kg）、
    /// 带连字符的同伴名词（co-workers）、德语连写复合数、cent ⇒ 一律**问一句**（同伴人数与价钱两个数都在），与 025c7141 相同。
    /// 第五 / 六稿把前五句钉成记每人那一份（50 / 50 / 50 / 6 / 50 —— 度量那句若 each 指每公斤就是单价当总价）。
    @Test("第七稿：日期说法 / 度量 / co-workers / 德语复合数 / cent ⇒ 问一句", arguments: [
        "dinner with 2 friends 3 days ago £50 each", "dîner avec 2 amis il y a 3 jours 50 € chacun",
        "cena con 2 amigos hace 3 días 50 € cada uno", "2 kg of cherries with 2 mates £6 each",
        "dinner with 2 co-workers £50 each", "zweiundzwanzig Bier mit 2 Freunden jeweils 3 €",
        "fünfundzwanzig Bier mit 2 Freunden jeweils 3 €", "cent huîtres avec 2 amis 1 € chacune",
    ])
    func dateMeasureAndCompoundBoundaries(_ text: String) {
        let sentence = LedgerSentenceRules.resolve(utterance: text, raw: [:], categories: ["Eating Out"], homeCurrency: "GBP")
        #expect(LedgerSentenceRules.unsupported(sentence) == .multipleAmounts)
        #expect(sentence.amount == nil)
    }

    /// ⛔ 反向哨兵（第六稿起）· **看得见的件数**：句里除了同伴人数与价钱之外还有一个阿拉伯数码的件数（「4 cervezas」「4 cocktails」
    /// 「cena con 2 amigos, 4 cervezas …」）⇒ 三个数（问一句），与 025c7141 相同（第五稿曾把其中一批记成单价）。
    @Test("阿拉伯数码件数 + 同伴人数 + 每人说法 ⇒ 问一句", arguments: [
        "4 cervezas con 2 amigos 3,50 € cada una", "4 cervejas com 2 amigos 3,50 € cada uma",
        "4 pintes avec 2 amis 6,50 € chacune", "4 cocktails avec 2 amis 7,50 € chacun",
        "4 Cocktails mit 2 Freunden jeweils 7,50 €", "6 tacos con 2 amigos €2 cada uno",
        "cena con 2 amigos, 4 cervezas 3,50 € cada una", "4 cocktails with 2 mates £7.50 a head",
        "no bar 4 cervejas com 2 amigos 3,50 € cada uma", "au bar 4 pintes avec 2 amis 6,50 € chacune",
        "im Biergarten 4 Cocktails mit 2 Freunden jeweils 7,50 €", "tapas con 2 amigos 6 tacos €2 cada uno",
        "3 croissants avec 2 amis 1,20 € chacun", "3 menus avec 2 collègues 12,90 € par personne",
        "2 pizzas avec 3 copains 11,50 € par tête", "dîner avec 2 amis, 4 desserts 6,00 € chacun",
        "3 burgers avec 2 colocs €9 chacun", "8 tapas avec 3 amis 4,50 € chacune",
        "2 Pizzas mit 3 Freunden pro Person 11,50 €", "im Biergarten 6 Radlers mit 3 Freunden jeweils 4,80 €",
        "Abendessen mit 2 Freunden, 4 Cocktails jeweils 8,50 €", "5 Donuts mit 2 Kolleginnen jeweils 1,50 €",
        "3 hamburguesas con 2 colegas 9,90 € por persona", "4 empanadas con 2 compañeros 2,50 € cada una",
        "cena con 3 amigos, 4 botellas de vino 15,00 € cada una", "2 pizzas con 3 amigos 12,50 € por cabeza",
        "8 churros con 2 amigos €1,50 cada uno", "3 mojitos con 2 amigas 7,00 € cada uno",
        "no bar 5 imperiais com 3 amigos 2,10 € cada uma", "4 caipirinhas com 2 companheiros €6 cada uma",
        "jantar com 2 amigos, 3 garrafas 12,00 € cada uma", "2 pizzas com 3 colegas 11,50 € por cabeça",
        "8 croquetes com 2 amigos 1,50 € cada um", "3 burgers with 2 colleagues £9.90 pp",
        "3 anos com 2 amigos 80,00 € cada um",
    ])
    func visibleItemCountSentencesAsk(_ text: String) {
        let candidates = LedgerSentenceRules.amountCandidates(in: text)
        if candidates.count != 3 {
            Issue.record("「\(text)」：读出 \(candidates.count) 个金额 \(candidates.map(\.token)) —— 件数、人数、价钱三个数都应当照旧在")
        }
        let sentence = LedgerSentenceRules.resolve(utterance: text, raw: [:], categories: ["Eating Out"], homeCurrency: "GBP")
        #expect(LedgerSentenceRules.unsupported(sentence) == .multipleAmounts)
        #expect(sentence.amount == nil)
    }

    /// ⭐ **「3 coffees 9.60」启发式的守卫补六语每人说法**（第六稿起，第七稿保留 —— 只会让启发式少触发；碑在 `LedgerSentenceRules.mentionsUnitPrice`）：
    /// 件数（或同伴人数）+ 复数名词 + 长得像钱的第二个数 + 每人 / 每个的说法 ⇒ 第二个数是单价（或每人那一份），⛔ 不是总价 ⇒ 两个数（问一句）。
    /// **这 30 句 025c7141 上全部被启发式记成一个数**（把第一个数当件数摘掉；零模型逐句见
    /// `docs/validation/release-followup-2026-10-11/assistant-fixes-r7/logs/testargs/` 的 before 那一列），第七稿问一句 ——
    /// 「记一笔 → 问一句」，比 025c7141 保守。
    /// 末 6 句（「dîner avec 2 amis 50,00 € chacun」「dinner with 2 friends £50 a head」…）第三至六稿由人数豁免记每人那一份，第七稿同样问一句。
    @Test("启发式守卫认六语每人说法、「80,00 € / €80」写法 ⇒ 两个数", arguments: [
        "6 tacos 3,50 € cada uno", "4 cocktails 7,50 € chacun",
        "4 Cocktails jeweils 7,50 €", "4 cervejas 3,50 € cada uma",
        "3 croissants 1,20 € chacun", "3 pizzas £12 a head",
        "3 burgers £9.90 pp", "3 cocktails €8 cada uno",
        "2 menus 12,50 € par personne", "4 pints with 2 mates £5.80 a person",
        "hotel 3 noches con 2 amigos 80,00 € cada una", "hotel 3 noches con 2 amigos €80 cada una",
        "hotel 3 noches con 2 amigos 80.00 € cada una", "Airbnb 3 nuits avec 2 amis 80,00 € chacun",
        "Airbnb 3 nuits avec 2 amis €80 chacun", "hotel 3 noites com 2 amigos 80,00 € cada um",
        "hotel 3 noites com 2 amigos €80 cada um", "Airbnb 3 nights with 2 mates £80.00 a head",
        "Airbnb 3 nights with 2 mates £80 a head", "3 verres avec 2 amis €5 chacun",
        "3 verres avec 2 amis 5,00 € chacun", "3 vasos con 2 amigos €5 cada uno",
        "2 copos com 3 amigos €5 cada um", "location 3 jours avec 2 amis 25,00 € chacun",
        "dîner avec 2 amis 50,00 € chacun", "dîner avec 2 amis €50 chacun",
        "cena con 2 amigos €50 cada uno", "jantar com 2 amigos 50,00 € cada um",
        "dinner with 2 friends £50 a head", "dinner with 2 mates £30 pp",
    ])
    func perPersonWordsGuardTheCountHeuristic(_ text: String) {
        #expect(LedgerSentenceRules.mentionsUnitPrice(text))
        let candidates = LedgerSentenceRules.amountCandidates(in: text)
        if candidates.count != 2 {
            Issue.record("「\(text)」：读出 \(candidates.count) 个金额 \(candidates.map(\.token)) —— 应当照旧两个（问一句）")
        }
        let sentence = LedgerSentenceRules.resolve(utterance: text, raw: [:], categories: ["Eating Out"], homeCurrency: "GBP")
        #expect(LedgerSentenceRules.unsupported(sentence) == .multipleAmounts)
    }

    /// ⛔ 反向哨兵（第六稿起）· **说出口的件数**（百 / 千 / 一打、德语连写复合数、说不准几个的数量词、西语 once + 复数）⇒ 问一句，
    /// 与 025c7141 相同；另钉休眠词表认得出（同 `latinItemCountSentencesAsk`）。
    @Test("百 / 千 / 一打 / 复合数 / 数量词 / once + 复数 ⇒ 问一句；休眠词表认得出件数", arguments: [
        "einundzwanzig Bier mit 2 Freunden jeweils 3 €", "vierunddreißig Austern mit 2 Freunden jeweils 2 €",
        "achtundvierzig Wings mit 3 Freunden jeweils 1 €", "hundert Austern mit 2 Freunden jeweils 1 €",
        "einhundert Austern mit 2 Freunden jeweils 1 €", "a hundred wings with 2 mates £1 each",
        "a thousand flyers with 2 mates £1 each", "cien alitas con 2 amigos 1 € cada una",
        "doscientas alitas con 2 amigos 1 € cada una", "cem asinhas com 2 amigos 1 € cada uma",
        "dozens of oysters with 2 mates £2 each", "une douzaine d'huîtres avec 2 amis 2 € chacune",
        "ein Dutzend Austern mit 2 Freunden jeweils 2 €", "una docena de ostras con 2 amigos 2 € cada una",
        "uma dúzia de ostras com 2 amigos 2 € cada uma", "a few pints with 2 mates £4.50 each",
        "several rounds with 3 mates £12 each", "quelques bières avec 2 amis 5 € chacun",
        "plusieurs verres avec 2 amis 5 € chacun", "ein paar Bier mit 2 Freunden jeweils 4 €",
        "einige Cocktails mit 2 Freunden jeweils 8 €", "mehrere Runden mit 3 Freunden jeweils 12 €",
        "algunas cervezas con 2 amigos 3 € cada una", "varias cañas con 2 amigos 2 € cada una",
        "algumas cervejas com 2 amigos 3 € cada uma", "várias rodadas com 3 amigos 12 € cada uma",
        "once cervezas con 2 amigos 2 € cada uno",
    ])
    func spokenCountWordSentencesAsk(_ text: String) {
        #expect(LedgerSentenceRules.hasLatinItemCount(text))
        let candidates = LedgerSentenceRules.amountCandidates(in: text)
        if candidates.count != 2 {
            Issue.record("「\(text)」：读出 \(candidates.count) 个金额 \(candidates.map(\.token)) —— 人数应当照旧留成第二个候选")
        }
        let sentence = LedgerSentenceRules.resolve(utterance: text, raw: [:], categories: ["Eating Out"], homeCurrency: "GBP")
        #expect(LedgerSentenceRules.unsupported(sentence) == .multipleAmounts)
    }

    /// ⭐ 第七稿（N-A9）改钉：**提到东西、但一个件数都没说**（光秃秃的复数名词 / 单数 + 阳性或不分性的每人说法，钟点）⇒ **问一句**，
    /// 与 025c7141 相同。第三至六稿把它们读成每人那一份（记 4.50 / 4.50 / 50 / 4.50 / 5 / 4 / 2 —— each 若指那几样东西就是单价当总价，
    /// 第六稿 README 的 B2′）。另钉休眠词表**不**把它们当件数（光秃秃的复数名词、冠词、钟点都不是件数）。
    @Test("第七稿：没说件数的 pints / beers / 钟点 + 每人说法 ⇒ 问一句", arguments: [
        "pints with 3 mates £4.50 each", "a pint with 3 mates £4.50 each",
        "dinner with 2 friends at 7pm £50 each", "beers with 2 mates £4.50 each",
        "bières avec 2 amis 5 € chacun", "Bier mit 2 Freunden jeweils 4 €",
        "tacos con 2 amigos 2 € cada uno",
    ])
    func uncountedItemsAsk(_ text: String) {
        #expect(!LedgerSentenceRules.hasLatinItemCount(text))
        let sentence = LedgerSentenceRules.resolve(utterance: text, raw: [:], categories: ["Eating Out"], homeCurrency: "GBP")
        #expect(LedgerSentenceRules.unsupported(sentence) == .multipleAmounts)
        #expect(sentence.amount == nil)
    }

    /// `latinItemCountMeasures` 的每个词都是量词表里的词（只有被量词**吃掉**的件数才是看不见的件数 —— 收一个不在量词表里的词是白挡；
    /// 碑在 `latinItemCountMeasures`，第七稿起休眠）。另钉写成字的件数那张表的收词边界（冠词 / once / par / some / 不定冠词复数⛔ 不收，
    /// 德语连写复合数按词形认）—— 上架后 B097 重做时这几条边界是前提。
    @Test("休眠词表：东西量词表是量词表的子集；写成字的件数收词边界")
    func itemCountMeasuresAreQuantifiers() {
        for word in LedgerSentenceRules.latinItemCountMeasures {
            if !LedgerSentenceRules.nonMoneySuffixes.contains(word) {
                Issue.record("「\(word)」不在 nonMoneySuffixes 里 —— 它前面的数本来就是金额候选，不需要这道挡")
            }
        }
        // 写成字的基数词那张表⛔ 不收「一」那一档（六语里它们同时是冠词：a pint / un verre / ein Bier / una cerveza / um copo）；
        // ⛔ 也不收西语 once（十一）—— 英文「once a month」（碑在 `AssistantLexiconL10n.sCountNumberWords`）。
        for article in ["one", "a", "an", "un", "une", "ein", "eine", "uno", "una", "um", "uma", "once"] {
            if LedgerSentenceRules.latinCountNumberWords.contains(article) {
                Issue.record("「\(article)」进了 latinCountNumberWords —— 冠词 / 英文常用词会把一批「a pint with 3 mates」那样的句子都挡掉")
            }
        }
        // 时间 / 次数量词收进来之后，人数与钟点照旧⛔ 不收（碑在 `latinItemCountMeasures`）。
        for word in ["people", "person", "persons", "of us", "personnes", "personen", "personas", "pessoas", "am", "pm"] {
            if LedgerSentenceRules.latinItemCountMeasures.contains(word) {
                Issue.record("「\(word)」进了 latinItemCountMeasures —— 人数 / 钟点不是 each 能落上去的件数")
            }
        }
        for word in ["nights", "days", "hours", "times", "sessions", "nuits", "nächte", "noches", "noites", "fois", "mal", "veces", "vezes"] {
            if !LedgerSentenceRules.latinItemCountMeasures.contains(word) {
                Issue.record("「\(word)」不在 latinItemCountMeasures 里 —— 时间 / 次数量词是看不见的件数")
            }
        }
        // ⛔ 西葡「par」（un par de）—— 法语「par personne」就是每人说法本身；⛔ 不定冠词复数 / 英文 some 也不收
        //    （碑在 `AssistantLexiconL10n.sCountNumberWords`）。
        for word in ["par", "some", "unos", "unas", "uns", "umas", "des"] {
            if LedgerSentenceRules.isCountNumberWord(word) {
                Issue.record("「\(word)」被当成了件数 —— 它几乎出现在每一句里（par 还是「par personne」的一半）")
            }
        }
        // 德语复合数按词形认；「Jahr」「Hund」这类只像不是的词不算，「Hundert…」一律算。
        for word in ["zweiundzwanzig", "fünfundzwanzig", "fuenfundzwanzig", "einundneunzig", "hundert", "einhundert", "zweihundertfünfzig", "tausend"] {
            if !LedgerSentenceRules.isCountNumberWord(word) { Issue.record("「\(word)」没被认成写成字的件数") }
        }
        for word in ["und", "zwanzigste", "hund", "jahr", "freunden", "jeweils"] {
            if LedgerSentenceRules.isCountNumberWord(word) { Issue.record("「\(word)」被误认成了写成字的件数") }
        }
    }
}

// MARK: - ④ 借出方向与对手方

@Suite("AI 审计 · 记账句 · ④ 借出方向与对手方")
struct AiAuditSentenceLoanTests {

    @Test("借出：loaned / lent NAME / owes me / 借了…给 / 欠我 都落 .loan 且切得出对手方")
    func loanOut() {
        #expect(LedgerSentenceRules.kind(for: "loaned Anna £100") == .loan)
        #expect(LedgerSentenceRules.loanCounterparty("loaned Anna £100") == "Anna")
        #expect(LedgerSentenceRules.kind(for: "Lent Tom 50") == .loan)
        #expect(LedgerSentenceRules.loanCounterparty("Lent Tom 50") == "Tom")
        #expect(LedgerSentenceRules.kind(for: "Tom owes me £25") == .loan)
        #expect(LedgerSentenceRules.loanCounterparty("Tom owes me £25") == "Tom")
        #expect(LedgerSentenceRules.kind(for: "借了 500 块给小王") == .loan)
        #expect(LedgerSentenceRules.loanCounterparty("借了 500 块给小王") == "小王")
        #expect(LedgerSentenceRules.kind(for: "小王欠我 200") == .loan)
        #expect(LedgerSentenceRules.loanCounterparty("小王欠我 200") == "小王")
        #expect(LedgerSentenceRules.kind(for: "借给我妈 500") == .loan)
        #expect(LedgerSentenceRules.resolve(utterance: "Lent Tom 50", raw: [:], homeCurrency: "GBP").merchant == "Tom")
    }

    @Test("反向哨兵：借入一律 nil（判成借出 = 方向反了，比漏认贵一个量级）；代词不是人名")
    func loanInboundStaysNil() {
        #expect(LedgerSentenceRules.kind(for: "Tom lent me £40") == nil)
        #expect(LedgerSentenceRules.kind(for: "小王借给我 200") == nil)
        #expect(LedgerSentenceRules.kind(for: "I owe Tom 20") == nil)
        #expect(LedgerSentenceRules.kind(for: "跟小王借了 500") == nil)
        #expect(LedgerSentenceRules.kind(for: "borrowed 40 from Anna") == nil)
        #expect(LedgerSentenceRules.loanCounterparty("lent my brother 50") == nil)
        #expect(LedgerSentenceRules.loanCounterparty("he owes me 20") == nil)
    }
}

// MARK: - ⑤ 人情对手方

@Suite("AI 审计 · 记账句 · ⑤ 人情对手方")
struct AiAuditSentenceGiftTests {

    @Test("给 X 随 / gift for NAME 切出对手方，压过模型那一格")
    func giftCounterparty() {
        #expect(LedgerSentenceRules.giftCounterparty("给小张随了 800 的份子") == "小张")
        #expect(LedgerSentenceRules.giftCounterparty("给老李随礼 500") == "老李")
        #expect(LedgerSentenceRules.giftCounterparty("wedding gift 100 for Sam") == "Sam")
        let draft = LedgerSentenceRules.resolve(utterance: "wedding gift 100 for Sam",
                                                raw: ["merchant": "wedding gift"], homeCurrency: "GBP")
        #expect(draft.merchant == "Sam")
        #expect(draft.kind == nil)
        #expect(LedgerSentenceRules.resolve(utterance: "随了 800 份子", raw: [:], homeCurrency: "CNY").amount == 800)
        // 礼物名词不是店名（商户闸 ⑥）；而模型给的**真店名**照旧压过人名（礼物是普通消费：商户=店）
        #expect(LedgerSentenceRules.sanitizedMerchant("wedding gift", in: "wedding gift 100 for Sam") == nil)
        #expect(LedgerSentenceRules.sanitizedMerchant("份子", in: "给小张随了 800 的份子") == nil)
        #expect(LedgerSentenceRules.sanitizedMerchant("The Gift Shop", in: "The Gift Shop 20") == "The Gift Shop")
        let shop = LedgerSentenceRules.resolve(utterance: "birthday present for Tom, £30 at Waterstones",
                                               raw: ["merchant": "Waterstones"], homeCurrency: "GBP")
        #expect(shop.merchant == "Waterstones")
    }

    @Test("反向哨兵：没有人情词时「给」一个字都不切；小写的 for my sister 落 nil")
    func giftSentinels() {
        #expect(LedgerSentenceRules.giftCounterparty("给车加油 200") == nil)
        #expect(LedgerSentenceRules.giftCounterparty("birthday present for my sister 30") == nil)
        #expect(LedgerSentenceRules.giftCounterparty("gift card 50") == nil)
        #expect(LedgerSentenceRules.resolve(utterance: "给车加油 200", raw: [:], homeCurrency: "CNY").merchant == nil)
    }
}

// MARK: - ⑥ 报销档

@Suite("AI 审计 · 记账句 · ⑥ 报销档")
struct AiAuditSentenceClaimTests {

    @Test("reimburse / fronted / claiming it back / 公司会报")
    func reimbursable() {
        #expect(LedgerSentenceRules.kind(for: "work will reimburse me, hotel £120") == .reimbursable)
        #expect(LedgerSentenceRules.kind(for: "fronted £30 for the team lunch") == .reimbursable)
        #expect(LedgerSentenceRules.kind(for: "£65 train to Leeds, claiming it back") == .reimbursable)
        #expect(LedgerSentenceRules.kind(for: "打印机 800 公司会报") == .reimbursable)
    }

    @Test("反向哨兵：confronted 夹着 fronted 不算；裸「公司」不算")
    func reimbursableSentinels() {
        #expect(LedgerSentenceRules.kind(for: "confronted the landlord, £20 taxi") == nil)
        #expect(LedgerSentenceRules.kind(for: "公司楼下吃饭 30") == nil)
    }
}

// MARK: - ⑦ 相对日期

@Suite("AI 审计 · 记账句 · ⑦ 相对日期")
struct AiAuditSentenceDayTests {

    @Test("「上 / last / this past」前缀跟着星期词一起从 remainder 里剪掉（multiturn §3-①）")
    func lastPrefixIsCut() {
        let zh = LedgerSentenceRules.dayPrior("上周五的")
        #expect(zh.day == .lastWeekday(6))
        #expect(zh.remainder.trimmingCharacters(in: .whitespacesAndNewlines) == "的")
        let en = LedgerSentenceRules.dayPrior("it was last friday")
        #expect(en.day == .lastWeekday(6))
        #expect(en.remainder.trimmingCharacters(in: .whitespacesAndNewlines) == "it was")
        let past = LedgerSentenceRules.dayPrior("this past friday Nando's 24")
        #expect(past.day == .lastWeekday(6))
        #expect(!past.remainder.lowercased().contains("past"))
        #expect(LedgerSentenceRules.amountTokens(in: past.remainder) == ["24"])
    }

    @Test("last night / 三天前 / 今早 / tonight")
    func newDayWords() {
        #expect(LedgerSentenceRules.dayPrior("last night takeaway 18").day == .daysAgo(1))
        #expect(LedgerSentenceRules.dayPrior("三天前在星巴克花了 32").day == .daysAgo(3))
        #expect(LedgerSentenceRules.amountTokens(in: LedgerSentenceRules.dayPrior("三天前在星巴克花了 32").remainder) == ["32"])
        #expect(LedgerSentenceRules.dayPrior("今早咖啡 18").day == .today)
        #expect(LedgerSentenceRules.dayPrior("今早咖啡 18").said)
        #expect(LedgerSentenceRules.dayPrior("tonight's takeaway 18").day == .today)
    }

    @Test("反向哨兵：周五（没有上）仍是 recentWeekday；everyday 不是 yesterday；周末不认")
    func daySentinels() {
        #expect(LedgerSentenceRules.dayPrior("周五在星巴克花了 32").day == .recentWeekday(6))
        #expect(LedgerSentenceRules.dayPrior("my everyday coffee 3").day == .today)
        #expect(!LedgerSentenceRules.dayPrior("my everyday coffee 3").said)
        #expect(!LedgerSentenceRules.dayPrior("周末吃饭 100").said)
        #expect(!LedgerSentenceRules.dayPrior("weekend brunch 30").said)
    }
}

// MARK: - ⑧ 收入句拒绝

@Suite("AI 审计 · 记账句 · ⑧ 收入句拒绝")
struct AiAuditSentenceIncomeTests {

    @Test("发工资 / 到账 / 转了我 / salary / got paid / payday 一律 .income（⛔ 不是一张 5000 的支出草稿）")
    func incomeIsRefused() {
        #expect(LedgerSentenceRules.refusal(for: "发工资 5000") == .income)
        #expect(LedgerSentenceRules.refusal(for: "今天发了工资 8000") == .income)
        #expect(LedgerSentenceRules.refusal(for: "老公转了我 5000") == .income)
        #expect(LedgerSentenceRules.refusal(for: "兼职工资到账 1200") == .income)
        #expect(LedgerSentenceRules.refusal(for: "收到小王转来的 200") == .income)
        #expect(LedgerSentenceRules.refusal(for: "银行利息到账 12.5") == .income)
        #expect(LedgerSentenceRules.refusal(for: "salary came in 3000") == .income)
        #expect(LedgerSentenceRules.refusal(for: "got paid 3000 salary") == .income)
        #expect(LedgerSentenceRules.refusal(for: "payday! 2800 landed") == .income)
        #expect(LedgerSentenceRefusal.allCases.contains(.income))
    }

    @Test("反向哨兵：支出句不拒（工资卡 / 房贷利息 / income tax / paid meal）；退款那一档先赢")
    func incomeSentinels() {
        #expect(LedgerSentenceRules.refusal(for: "用工资卡付了 200") == nil)
        #expect(LedgerSentenceRules.refusal(for: "还了房贷利息 3000") == nil)
        #expect(LedgerSentenceRules.refusal(for: "income tax 200") == nil)
        #expect(LedgerSentenceRules.refusal(for: "paid meal for Tom 20") == nil)
        #expect(LedgerSentenceRules.refusal(for: "星巴克 32") == nil)
        #expect(LedgerSentenceRules.refusal(for: "退款到账 200") == .refund)
        // 「转我」后面没有数 = 一句分摊记账，⛔ 不拒（盲测 bu-gz-09）
        #expect(LedgerSentenceRules.refusal(for: "上礼拜六去 KTV 唱 K 我付了 200 后面他们转我") == nil)
        #expect(LedgerSentenceRules.refusal(for: "老公转我 5000 家用") == .income)
    }
}
