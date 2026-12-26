//
//  DraftAuditTests.swift
//  financeTests
//
//  把项目历史上**真实翻车过**的样本固化成测试。
//
//  这些数字不是编的，全部来自 OPTIMIZATION.md §0.1~0.3 里用真实小票 + 真实端侧模型
//  做的对照实验：
//    · 香港明星海鮮酒家：AI 抓了一道菜的 168.00，正确答案是「總計 711.5」；
//    · 荷兰 SAHAN：AI 把相邻两行的 14,21 粘成了 142.21；
//    · 阿鲁巴：AI 抓了 OCR 坏值 77.02，正确的是 7.02。
//
//  `DraftAudit` 存在的唯一理由就是让这三种情况在确认框上「点一下就能改对」。
//  测试保证的是：**这三笔都必须被标可疑，而且正确答案必须出现在候选里。**
//
//  ⚠️ 这是整条 AI 链路里唯一能离线跑的一环（纯 Foundation，不碰 SwiftData /
//  FoundationModels / Vision），所以它也是唯一能进 CI 的一环。别让它依赖上那些框架。
//

import Testing
import Foundation
import SwiftData
@testable import finance

// MARK: - 真实样本

private enum Fixtures {

    /// 香港明星海鮮酒家。干扰项齐全：单道菜 168.00、服务费前小计「合共 647.0」、
    /// 「服務費 64.5」，正确答案是最后的「總計 711.5」。
    static let hongKong = """
    明星海鮮酒家（北角）\tTel: 2570 1234
    清蒸魚\t168.00
    白灼蝦\t88.00
    合共\t647.0
    服務費\t64.5
    總計\t711.5
    """

    /// 荷兰 SAHAN 超市。逗号做小数分隔符；总额出现两次（TOTAAL 和 PIN Betaling）。
    static let netherlands = """
    SAHAN SUPERMARKT
    BISKUVI 1KG\t3,29
    TOTAAL Incl:\t14,21
    PIN Betaling\t14,21
    Datum 30-03-2019
    """

    /// 阿鲁巴。同一个金额在多行出现，其中一行被 OCR 读坏成 77.02。
    static let aruba = """
    SUPERFOOD PLAZA
    Item A\t7.02
    TOTAL\t7.02
    Cash\t10.00
    Change\t2.98
    """

    static func draft(amount: Double,
                      currency: String = "EUR",
                      merchant: String = "TEST SHOP",
                      category: String = "餐饮") -> TransactionDraft {
        TransactionDraft(amount: amount, currency: currency, merchant: merchant, categoryName: category)
    }
}

// MARK: - 金额解析

struct MoneyParsingTests {

    @Test("欧式逗号小数：8,27 是 8.27，不是 827")
    func commaDecimal() {
        #expect(DraftAudit.parseMoney("8,27") == 8.27)
        #expect(DraftAudit.parseMoney("14,21") == 14.21)
    }

    @Test("千分位两种写法都要还原成同一个数")
    func thousandsSeparators() {
        #expect(DraftAudit.parseMoney("1.234,56") == 1234.56)
        #expect(DraftAudit.parseMoney("1,234.56") == 1234.56)
    }

    @Test("三位小数不是金额小数点，按千分位处理")
    func threeDigitGroupIsNotDecimal() {
        #expect(DraftAudit.parseMoney("1,234") == 1234)
    }

    @Test("0 和负数不是有效金额")
    func rejectsNonPositive() {
        #expect(DraftAudit.parseMoney("0") == nil)
        #expect(DraftAudit.parseMoney("0.00") == nil)
    }

    @Test("同一行的两个数字不能被粘成一个")
    func doesNotGlueAdjacentNumbers() {
        // 这正是荷兰小票翻车的形状：两个 14,21 挨着。
        // 空格没有被放进数字的字符类里，所以只能解析出两个独立的 14.21。
        let mentions = DraftAudit.moneyMentions(in: "TOTAAL\t14,21 14,21")
        #expect(mentions.allSatisfy { $0.value == 14.21 })
        #expect(!mentions.contains { $0.value > 100 })
    }

    @Test("日期里的数字不算钱")
    func datesAreNotMoney() {
        let mentions = DraftAudit.moneyMentions(in: "Datum 30-03-2019")
        #expect(mentions.isEmpty)
    }

    @Test("点号分隔的日期不能被当成金额")
    func dottedDatesAreNotMoney() {
        // 回归测试。`30.03.2019` 和「数字 + 千分位」长得一模一样，没有分组长度校验就会
        // 被读成 30032019：卡片上会多出一颗「点一下就记三千万」的胶囊，而且它对不上
        // AI 的金额，会让接地校验误报「这个金额是拼出来的」。
        #expect(DraftAudit.parseMoney("30.03.2019") == nil)
        #expect(DraftAudit.parseMoney("2019.03.30") == nil)
        #expect(DraftAudit.parseMoney("1.5.2019") == nil)
        #expect(DraftAudit.moneyMentions(in: "Datum 30.03.2019").isEmpty)

        // 真的千分位不能被误伤。
        #expect(DraftAudit.parseMoney("1.234.567") == 1234567)
        #expect(DraftAudit.parseMoney("12.345.678,90") == 12345678.90)
    }

    @Test("负号开头的支出金额要认（微信/支付宝/银行流水就是这么印的）")
    func leadingMinusIsSpentAmountNotADate() {
        // 回归测试，锁的是 `isBoundedByDateLikePunctuation` 里那条「再往前看一格」。
        // 挡日期的规则是「数字紧邻 - 就不是钱」，但 `-15.00` 的 `-` 是负号不是日期分隔符。
        // 一旦退化成无条件拒绝，微信/支付宝/银行流水这类**主力输入**会静默全灭：
        //   · `amountChoices` 空 → anyOf 金额约束被关掉（正是拦住「42.28+21.14 编成 63.42」那条）；
        //   · 候选胶囊只剩「当前」一颗，用户没得可改；
        //   · AI 失败时 `heuristicDraft` 兜底成 0。
        // 三条都不报错，所以只能靠测试守。
        #expect(DraftAudit.moneyMentions(in: "-15.00").map(\.value) == [15.00])
        #expect(DraftAudit.moneyMentions(in: "¥-15.00").map(\.value) == [15.00])
        #expect(DraftAudit.moneyMentions(in: "- 15.00").map(\.value) == [15.00])
        #expect(DraftAudit.moneyMentions(in: "$-1,234.56").map(\.value) == [1234.56])

        // 对照组：`-` 前面是数字时仍然是日期，必须继续挡住（别为了上面几条把这条放开）。
        #expect(DraftAudit.moneyMentions(in: "Datum 30-03-2019").isEmpty)
        #expect(DraftAudit.moneyMentions(in: "2019-03-30").isEmpty)
    }

    @Test("支付宝账单：负号金额要一路走通到候选和兜底草稿")
    func alipayNegativeAmountFlowsDownstream() {
        // 端到端守一遍，因为真正会痛的是下游而不是 `moneyMentions` 本身。
        let ocr = """
        支付宝
        付款成功
        -15.00
        商家 星巴克
        2026-07-19 08:31
        """
        let mentions = DraftAudit.moneyMentions(in: ocr)
        #expect(mentions.map(\.value) == [15.00])
        // 候选里要真的有 15.00 可点，而不是只剩「当前」那一颗。
        #expect(DraftAudit.amountCandidates(mentions: mentions, current: 0)
                    .contains { Double($0.value) == 15.00 })
        // AI 失败时的兜底不能是 0。
        #expect(DraftAudit.heuristicDraft(ocrText: ocr).amount == 15.00)
    }

    @Test("空格千分位（法/波/捷小票）要认成一个数，而不是拆成两个假金额")
    func spaceThousandsSeparator() {
        // 回归测试。拆开的话真正的 1234.56 一个 mention 都对不上，
        // 接地校验会把一张全对的小票误报成「金额是拼出来的」。
        let mentions = DraftAudit.moneyMentions(in: "TOTAL\t1 234,56 EUR")
        #expect(mentions.contains { $0.value == 1234.56 })

        // 但同一行两个独立金额**绝不能**被粘起来（这正是要抓的那类错误，不能自己制造）。
        let two = DraftAudit.moneyMentions(in: "TOTAL\t168.00 711.50 HKD")
        #expect(two.contains { $0.value == 168.00 })
        #expect(two.contains { $0.value == 711.50 })
        #expect(!two.contains { $0.value > 1000 })
    }

    @Test("原文里印着 £ 时，AI 说 EUR 也不算数")
    func printedSymbolBeatsTheModel() {
        // 真实翻车样本：Amazon.co.uk 购物车页印着 £，符号识别也判对了 GBP，
        // 但当时的代码让 AI 的 EUR 赢了 —— 一笔英镑消费被记成欧元。
        let decided = DraftAudit.decideCurrency(ocrText: "Subtotal £42.28\n£21.14",
                                                aiCurrency: "EUR",
                                                homeCurrency: "GBP")
        #expect(decided.code == "GBP")
        #expect(decided.certain)   // 唯一符号线索 = 铁证，不必再问用户
    }

    @Test("HK$ 不能同时被判成 HKD 和 USD")
    func longestCurrencySymbolWins() {
        // "$" 是 "HK$" 的子串，逐个 contains 会凭空多出一个币种，
        // 「一张截图只有一种币种」这个强约束就用不上了。
        #expect(DraftAudit.currencyFromSymbols(in: "總計\tHK$711.50") == ["HKD"])
        #expect(DraftAudit.decideCurrency(ocrText: "總計\tHK$711.50",
                                          aiCurrency: "CNY", homeCurrency: "GBP").code == "HKD")
    }

    @Test("一点币种线索都没有时，退到本币而不是乱猜")
    func fallsBackToHomeCurrency() {
        let decided = DraftAudit.decideCurrency(ocrText: "支付成功\n38.00",
                                                aiCurrency: "XX",   // 无效代码
                                                homeCurrency: "GBP")
        #expect(decided.code == "GBP")
        #expect(!decided.certain)
    }

    @Test("候选顺序：原文符号 > 主要币种 > 常用 > AI 的猜测")
    func currencyCandidatesAreRankedByEvidence() {
        let candidates = DraftAudit.currencyCandidates(current: "EUR",
                                                       fromSymbols: ["GBP"],
                                                       homeCurrency: "GBP",
                                                       recentlyUsed: ["CNY"])
        #expect(candidates.first?.value == "GBP")
        // 不再往候选里塞和用户无关的硬编码币种。
        #expect(!candidates.contains { $0.value == "HKD" })
    }

    @Test("负号金额要认得出来 —— 微信/支付宝/银行明细全靠它")
    func negativeAmountsAreStillMoney() {
        // 回归测试，这个 bug 很贵：`-` 被一刀切当成日期分隔符，于是在**最常见的付款页上**
        //   · 喂给模型的候选集为空 → anyOf 约束静默关闭（防凭空加法的保护没了）；
        //   · 给用户的候选也为空 → 确认时一个可点的选项都没有。
        #expect(DraftAudit.moneyMentions(in: "支付成功\n-15.00").map(\.value) == [15.0])
        #expect(DraftAudit.moneyMentions(in: "TESCO STORES\t-42.28").map(\.value) == [42.28])
        #expect(DraftAudit.moneyMentions(in: "退款\t£-5.00").map(\.value) == [5.0])

        // 但日期和区间仍然不能被当成钱。
        #expect(DraftAudit.moneyMentions(in: "Datum 30-03-2019").isEmpty)
        #expect(DraftAudit.moneyMentions(in: "Date: 2019-03-30").isEmpty)
        #expect(DraftAudit.moneyMentions(in: "营业时间 10-15").isEmpty)
    }

    @Test("币种前缀不能把语义标签吃掉")
    func currencyPrefixDoesNotSwallowTheLabel() {
        // 阿鲁巴小票是 `Cash⇥Afl. 10.00`：只取「数字前最后一列」会得到 "Afl."，
        // 于是 Cash 这个诱饵关键词丢了，递出去的现金会被摆到用户面前当可选项。
        let mentions = DraftAudit.moneyMentions(in: "TOTAL\tAfl. 7.02\nCash\tAfl. 10.00")
        let cash = mentions.first { $0.value == 10.00 }
        #expect(cash?.isDecoy == true)
        // 用户看到的候选里不该有「递出去的现金」。
        let candidates = DraftAudit.amountCandidates(mentions: mentions, current: 7.02)
        #expect(!candidates.contains { $0.value == "10.00" })
    }

    @Test("本地币种缩写要归一成 ISO —— 否则静默退回本币")
    func localCurrencyAbbreviationsAreCanonicalised() {
        // 阿鲁巴小票印的是 AFL，ISO 其实是 AWG。不归一的话 isKnownCurrencyCode 判无效，
        // 于是一笔阿鲁巴消费被静默记成英镑。
        #expect(DraftAudit.canonicalCurrency("AFL") == "AWG")
        #expect(DraftAudit.decideCurrency(ocrText: "TOTAL\tAfl. 7.02",
                                          aiCurrency: "AFL", homeCurrency: "GBP").code == "AWG")
        #expect(DraftAudit.canonicalCurrency("GBP") == "GBP")   // 本来就是 ISO 的别动
    }

    @Test("AI 编出来的日期要被丢掉")
    func inventedDatesAreRejected() {
        // 实测：Apple Pay 那种只有金额和卡号的页面上，模型凭空造了个 2024-04-01。
        // 日期错了不显眼，却会把这笔排进错误的月份、让月度合计和分析页一起算错。
        #expect(!DraftAudit.isDateGrounded("2024-04-01", in: "Done\n£4.85\nPret A Manger\nVisa"))
        #expect(DraftAudit.isDateGrounded("2019-03-30", in: "Datum 30-03-2019"))
        #expect(DraftAudit.isDateGrounded("none", in: "Done\n£4.85"))   // 没编就不算编
        // 银行明细的英文月份写法也要认得，否则真日期会被当成编的丢掉。
        #expect(DraftAudit.printedDates(in: "14 Mar 2026\tCard payment").contains("2026-03-14"))
    }

    @Test("字母 z 不是货币符号")
    func latinZIsNotCurrency() {
        // 回归测试：CharacterSet(charactersIn: "…zł") 会把 z 单独当成一个货币符号，
        // 于是「Pizza Margherita 2」被判成货币行，裸的 2 绕过噪音闸门混进候选。
        #expect(DraftAudit.lineLooksMonetary("Pizza Margherita 2") == false)
        #expect(DraftAudit.lineLooksMonetary("SUMA 8,27 zł") == true)
    }
}

// MARK: - 三个真实翻车样本

struct DraftAuditRealSamplesTests {

    @Test("香港：AI 抓了一道菜 168.00 → 必须标可疑，且 711.5 要在候选里")
    func hongKongWrongAmountIsFlagged() {
        let audit = DraftAudit.audit(draft: Fixtures.draft(amount: 168.0, currency: "HKD"),
                                     ocrText: Fixtures.hongKong)

        #expect(audit.isFlagged(.amount))
        // 金额必须是默认展开的那一格 —— 分类哪怕更「可疑」也得让位，钱最重要。
        #expect(audit.focus == .amount)

        let values = audit.candidates(.amount).map(\.value)
        #expect(values.contains("711.50"))
        // 证据那一行必须写出它在小票上的标签，否则用户没法判断该点哪个。
        let total = audit.candidates(.amount).first { $0.value == "711.50" }
        #expect(total?.evidenceZH?.contains("總計") == true)
    }

    @Test("香港：AI 抓对 711.5 时不该报警")
    func hongKongCorrectAmountIsQuiet() {
        let audit = DraftAudit.audit(draft: Fixtures.draft(amount: 711.5, currency: "HKD"),
                                     ocrText: Fixtures.hongKong)
        #expect(!audit.isFlagged(.amount))
    }

    @Test("荷兰：凭空拼出来的 142.21 必须被接地校验抓住")
    func netherlandsGluedAmountIsFlagged() {
        let audit = DraftAudit.audit(draft: Fixtures.draft(amount: 142.21),
                                     ocrText: Fixtures.netherlands)

        #expect(audit.isFlagged(.amount))
        #expect(audit.suspicion(.amount)?.score == 1.0)   // 原文里根本找不到 = 最高可疑度
        #expect(audit.candidates(.amount).map(\.value).contains("14.21"))
    }

    @Test("荷兰：小票上印着日期而 AI 说没有 → 标可疑并把日期摆进候选")
    func netherlandsPrintedDateIsOffered() {
        let audit = DraftAudit.audit(draft: Fixtures.draft(amount: 14.21),
                                     ocrText: Fixtures.netherlands,
                                     aiDateRaw: "none")

        #expect(audit.isFlagged(.date))
        // 日在前：30-03-2019 是 3 月 30 日，不是 3 月 30 号被读成别的。
        #expect(audit.candidates(.date).map(\.value).contains("2019-03-30"))
    }

    @Test("阿鲁巴：Cash / Change 不能进候选，它们不是消费金额")
    func arubaDecoysAreExcluded() {
        let audit = DraftAudit.audit(draft: Fixtures.draft(amount: 7.02, currency: "USD"),
                                     ocrText: Fixtures.aruba)
        let values = audit.candidates(.amount).map(\.value)
        #expect(!values.contains("10.00"))   // Cash = 递出去的钱
        #expect(!values.contains("2.98"))    // Change = 找零
    }
}

// MARK: - 上标便士还原

struct SuperscriptPriceTests {

    /// 真实 Amazon.co.uk 购物车截图的 OCR 输出（逐字复制，`£42²⁸` 被 Vision 读成 `£4228`）。
    private let amazonOCR = """
    = • amazon.co.uk\tSign in ›
    Delivering to Edinburgh EH14 - Update location v
    Subtotal £4228
    Proceed to checkout (2 items)
    Vero Moda Women's Vmtanya Mr
    £2114
    In stock
    """

    @Test("Amazon 的上标便士要还原成小数 —— 不还原就是 100 倍的错")
    func restoresAmazonSuperscriptPence() {
        let (text, changed) = DraftAudit.normalizeSuperscriptPrices(amazonOCR)
        #expect(changed)
        #expect(text.contains("£42.28"))
        #expect(text.contains("£21.14"))
        #expect(DraftAudit.moneyMentions(in: text).contains { $0.value == 42.28 })
    }

    @Test("页面上只要有一个显式小数价，就不许再猜 —— £150 不能变成 £1.50")
    func leavesGenuineIntegersAloneWhenThePageUsesDecimals() {
        let receipt = """
        CORNER SHOP
        Milk\t£3.29
        TOTAL\t£150
        """
        let (text, changed) = DraftAudit.normalizeSuperscriptPrices(receipt)
        #expect(!changed)
        #expect(text.contains("£150"))
        #expect(!text.contains("£1.50"))
    }

    @Test("裸金额（前面没有货币符号）一律不碰")
    func ignoresAmountsWithoutACurrencySymbol() {
        let (_, changed) = DraftAudit.normalizeSuperscriptPrices(Fixtures.hongKong)
        #expect(!changed)
    }

    @Test("¥ 刻意不还原 —— 它可能是无小数的日元")
    func doesNotTouchYen() {
        let (text, changed) = DraftAudit.normalizeSuperscriptPrices("お会計\t¥3800")
        #expect(!changed)
        #expect(text.contains("¥3800"))
    }

    @Test("一两位数没有便士可分")
    func ignoresShortAmounts() {
        let (_, changed) = DraftAudit.normalizeSuperscriptPrices("Total £42")
        #expect(!changed)
    }

    @Test("还原过就必须在卡片上标出来 —— 这一步终究是推断")
    func restoredAmountIsFlaggedForReview() {
        let (text, _) = DraftAudit.normalizeSuperscriptPrices(amazonOCR)
        let draft = TransactionDraft(amount: 42.28, currency: "GBP",
                                     merchant: "amazon.co.uk", categoryName: "日用")
        let audit = DraftAudit.audit(draft: draft, ocrText: text,
                                     knownCategories: ["日用"], ruleSuggestion: "日用",
                                     superscriptRestored: true)
        #expect(audit.isFlagged(.amount))
        #expect(audit.focus == .amount)
    }
}

// MARK: - 喂给 AI 的金额候选集

struct AmountChoiceTests {

    @Test("候选集就是原文里出现过的金额，去重、保持原文顺序")
    func choicesMirrorTheText() {
        let choices = TransactionAIAnalyzer.amountChoices(in: Fixtures.hongKong)
        #expect(choices == ["168.00", "88.00", "647.00", "64.50", "711.50"])
    }

    @Test("同一个金额出现两次只给一个候选")
    func choicesAreDeduplicated() {
        // 荷兰小票的 14,21 在 TOTAAL 和 PIN Betaling 两行各出现一次。
        let choices = TransactionAIAnalyzer.amountChoices(in: Fixtures.netherlands)
        #expect(choices.filter { $0 == "14.21" }.count == 1)
    }

    @Test("候选集封顶 20 个，且优先保住最像总额的那些")
    func choicesAreCappedButKeepTheTotal() {
        var lines = (1...40).map { "Item \($0)\t\(Double($0) + 0.5)" }
        lines.append("TOTAL\t999.99")
        let choices = TransactionAIAnalyzer.amountChoices(in: lines.joined(separator: "\n"))
        #expect(choices.count <= 20)
        // 截断是按「有多像总额」排的，所以真正的总额绝不能被截掉 ——
        // 掉了的话模型就只能在错的里面选，而且用户在卡片上也点不到正确答案。
        #expect(choices.contains("999.99"))
    }

    @Test("一个金额都捞不到时给空集 —— 调用方会退回自由 Double，不能把模型锁死在空选项里")
    func noChoicesWhenThereIsNoMoney() {
        #expect(TransactionAIAnalyzer.amountChoices(in: "没有任何金额的一段文字").isEmpty)
    }
}

// MARK: - 分层与商户

struct DraftAuditTierTests {

    @Test("全对的草稿 = Tier 0：卡片保持朴素，2 次点击存完")
    func cleanDraftIsTierZero() {
        let audit = DraftAudit.audit(draft: Fixtures.draft(amount: 711.5,
                                                           currency: "HKD",
                                                           merchant: "明星海鮮酒家",
                                                           category: "餐饮"),
                                     ocrText: Fixtures.hongKong,
                                     ruleSuggestion: "餐饮",
                                     aiDateRaw: "none")
        #expect(audit.tier == .zero)
        #expect(audit.focus == nil)
    }

    @Test("商户名是乱码 → Tier 2，并且禁止学规则")
    func garbageMerchantBlocksRuleLearning() {
        let audit = DraftAudit.audit(draft: Fixtures.draft(amount: 7.02, merchant: "###"),
                                     ocrText: Fixtures.aruba)
        #expect(audit.tier == .two)
        #expect(audit.blocksRuleLearning)
    }

    @Test("AI 整条失败 → Tier 2，但启发式草稿要能凑出总额")
    func heuristicDraftFindsTheTotal() {
        let draft = DraftAudit.heuristicDraft(ocrText: Fixtures.hongKong)
        // 没有 AI 参与，纯靠「總計」这个标签就该拿到正确答案。
        #expect(draft.amount == 711.5)
        #expect(draft.merchant.contains("明星"))

        let audit = DraftAudit.audit(draft: draft, ocrText: Fixtures.hongKong, aiFailed: true)
        #expect(audit.tier == .two)
    }

    @Test("非法币种代码必须被标出来")
    func invalidCurrencyIsFlagged() {
        let audit = DraftAudit.audit(draft: Fixtures.draft(amount: 7.02, currency: "XX"),
                                     ocrText: Fixtures.aruba)
        #expect(audit.isFlagged(.currency))
    }

    @Test("focus 不能落在一个没有候选的字段上（否则点开是一片空白）")
    func focusNeverLandsOnAnEmptyCandidateList() {
        // 全新安装：分类表是空的，AI 也没归类 —— 分类必然被标可疑而候选一个都没有。
        let audit = DraftAudit.audit(draft: Fixtures.draft(amount: 7.02,
                                                           currency: "USD",
                                                           category: "Uncategorized"),
                                     ocrText: Fixtures.aruba,
                                     knownCategories: [])
        #expect(audit.isFlagged(.category))
        #expect(audit.candidates(.category).isEmpty)
        #expect(audit.focus != .category)
        if let focus = audit.focus {
            #expect(!audit.candidates(focus).isEmpty)
        }
    }
}

// MARK: - 规则语义（账本「越用越错」的唯一入口）

@MainActor
struct RuleIntentTests {

    private func openSession(merchant: String = "Tesco",
                             category: String = "日用",
                             ocr: String = Fixtures.aruba) -> String {
        let draft = Fixtures.draft(amount: 7.02, merchant: merchant, category: category)
        let audit = DraftAudit.audit(draft: draft, ocrText: ocr)
        return DraftEditStore.shared.open(draft: draft, audit: audit)
    }

    @Test("什么都没改 = AI 的猜测 → learnIfAbsent（绝不覆盖用户已确认的）")
    func untouchedLearnsIfAbsent() {
        let token = openSession()
        defer { DraftEditStore.shared.close(token) }
        #expect(DraftEditStore.shared.ruleIntent(for: token) == .learnIfAbsent)
    }

    @Test("用户亲手挑了分类 → upsert（必须能覆盖旧规则）")
    func categoryEditUpserts() {
        let token = openSession()
        defer { DraftEditStore.shared.close(token) }
        DraftEditStore.shared.apply(token, field: .category, rawValue: "餐饮")
        #expect(DraftEditStore.shared.ruleIntent(for: token) == .upsert)
    }

    @Test("挑了分类但关掉了「记住」→ none（只改这一笔）")
    func categoryEditWithoutRememberDoesNotWrite() {
        let token = openSession()
        defer { DraftEditStore.shared.close(token) }
        DraftEditStore.shared.apply(token, field: .category, rawValue: "餐饮")
        DraftEditStore.shared.toggleRemember(token)
        #expect(DraftEditStore.shared.ruleIntent(for: token) == .none)
    }

    @Test("只改了金额 → none：这个动作本身就是在说「AI 判错了」")
    func amountEditSuppressesRuleLearning() {
        let token = openSession()   // 草稿里的金额是 7.02
        defer { DraftEditStore.shared.close(token) }
        DraftEditStore.shared.apply(token, field: .amount, rawValue: "10.00")
        #expect(DraftEditStore.shared.session(token)?.touched.contains(.amount) == true)
        #expect(DraftEditStore.shared.ruleIntent(for: token) == .none)
    }

    @Test("商户名不可信 → 永远 none，不能拿乱码当规则 key")
    func garbageMerchantNeverWritesRules() {
        let token = openSession(merchant: "###")
        defer { DraftEditStore.shared.close(token) }
        DraftEditStore.shared.apply(token, field: .category, rawValue: "餐饮")
        #expect(DraftEditStore.shared.ruleIntent(for: token) == .none)
    }

    @Test("写一个和现在一模一样的值，不算「用户动过」")
    func rewritingTheSameValueIsNotAnEdit() {
        // 回归测试，这是一条真实的规则毒化路径：
        // App 内表单保存时会无条件把最终分类回写一次（ruleIntent 里），
        // 卡片上也可能点回「当前」那颗胶囊。如果这算「用户改过分类」，
        // AI 猜的分类就会被当成用户确认过的，去 upsert 覆盖掉用户自己建的规则。
        let token = openSession(category: "日用")
        defer { DraftEditStore.shared.close(token) }

        DraftEditStore.shared.apply(token, field: .category, rawValue: "日用")
        #expect(DraftEditStore.shared.session(token)?.touched.isEmpty == true)
        #expect(DraftEditStore.shared.ruleIntent(for: token) == .learnIfAbsent)

        // 真的换了值才算。
        DraftEditStore.shared.apply(token, field: .category, rawValue: "餐饮")
        #expect(DraftEditStore.shared.ruleIntent(for: token) == .upsert)
    }

    @Test("点回当前日期那颗胶囊（只有年月日）不算改动")
    func rewritingTheSameDayIsNotAnEdit() {
        let token = openSession()
        defer { DraftEditStore.shared.close(token) }
        let today = ConfirmDraftSnippetIntent.dateKey(Date())

        DraftEditStore.shared.apply(token, field: .date, rawValue: today)
        #expect(DraftEditStore.shared.session(token)?.touched.contains(.date) == false)
    }
}

// MARK: - 规则读写口径必须一致

@MainActor
struct RuleMatchingTests {

    /// 内存容器，不碰真账本。用**当前** versioned schema，和生产容器同一份定义。
    ///
    /// ⚠️ 必须跟着生产容器走：`LedgerSchemaV2` 自 2026-08-11 起、`LedgerSchemaV3` 自
    /// 2026-08-17 起都是**冻结副本**（嵌套的 `LedgerSchemaV3.CategoryRule` 等），
    /// 拿它们建容器再喂给 `TransactionManager` 就是拿一个不含顶层活模型的 schema
    /// 去 fetch 顶层活模型 —— 实测在 `allRules()` 里直接 trap（EXC_BREAKPOINT，
    /// 整个测试进程连坐）。
    private func makeManager() throws -> TransactionManager {
        let schema = Schema(versionedSchema: StreetSchemaV1.self)
        let container = try ModelContainer(
            for: schema,
            configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        return TransactionManager(context: ModelContext(container))
    }

    @Test("归一化能命中的规则，改分类时必须改**那一条**，不能另插一条")
    func upsertUpdatesTheRuleThatActuallyMatched() throws {
        let m = try makeManager()
        try m.upsertRule(merchant: "Tesco", category: "餐饮")

        // 匹配是归一化的：TESCO STORES 3421 命中 Tesco。
        #expect(m.suggestCategory(for: "TESCO STORES 3421") == "餐饮")

        // 在带门店号的写法上纠正分类。
        try m.upsertRule(merchant: "TESCO STORES 3421", category: "日用")

        // ⚠️ 回归点：以前写入是**精确**的 —— 会新插一条 `TESCO STORES 3421 → 日用`，
        // 而真正在起作用的 `Tesco → 餐饮` 原封不动，下一笔继续错、且永远修不掉。
        #expect(m.allRules().count == 1)
        #expect(m.allRules().first?.merchantKeyword == "Tesco")
        #expect(m.suggestCategory(for: "TESCO STORES 3421") == "日用")
        #expect(m.suggestCategory(for: "Tesco") == "日用")
    }

    @Test("幂等守卫命中时必须**说出来**，而不是静默吞掉一笔")
    func duplicateIsReportedNotSwallowed() throws {
        let m = try makeManager()
        let first = try m.save(amount: 2.50, currency: "GBP", merchant: "Costa")
        #expect(first.wasDuplicate == false)

        // 一分钟内又记一笔一模一样的：守卫会命中。
        let second = try m.save(amount: 2.50, currency: "GBP", merchant: "Costa")
        #expect(second.wasDuplicate == true)
        #expect(second.transaction.persistentModelID == first.transaction.persistentModelID)

        // ⚠️ 回归点：以前这里只 return duplicate，调用方照常弹「已保存」——
        // 于是真的连买两杯咖啡时，第二杯静默消失、你还以为记上了。
        // 现在调用方拿得到 wasDuplicate，可以问用户。
        let forced = try m.save(amount: 2.50, currency: "GBP", merchant: "Costa",
                                allowDuplicate: true)
        #expect(forced.wasDuplicate == false)
        #expect(forced.transaction.persistentModelID != first.transaction.persistentModelID)
    }

    @Test("币种不同就不算重复")
    func differentCurrencyIsNotDuplicate() throws {
        let m = try makeManager()
        _ = try m.save(amount: 12.30, currency: "GBP", merchant: "Tesco")
        let other = try m.save(amount: 12.30, currency: "CNY", merchant: "Tesco")
        #expect(other.wasDuplicate == false)
    }

    @Test("matchingRule 和 suggestCategory 是同一个匹配器")
    func oneMatcherOnly() throws {
        let m = try makeManager()
        try m.upsertRule(merchant: "Tesco", category: "日用")
        let rule = m.matchingRule(for: "TESCO STORES 3421")
        #expect(rule?.merchantKeyword == "Tesco")
        #expect(rule?.category == m.suggestCategory(for: "TESCO STORES 3421"))
        // 没有规则时两者都要给出「没有」。
        #expect(m.matchingRule(for: "Nando's") == nil)
        #expect(m.suggestCategory(for: "Nando's") == "Uncategorized")
    }
}

// MARK: - 规则优先于 AI（§0.8 ⑤ 方向对调）

@MainActor
struct RulePrecedenceTests {

    /// 模拟 intent 层做完对调之后的入参：草稿分类**已经是**规则值（rule），
    /// AI 的原值（ai）走 `aiCategory` 进来。金额/日期都给对的，让分类成为唯一疑点。
    private func swappedAudit(rule: String = "日用", ai: String? = "餐饮") -> DraftAudit {
        DraftAudit.audit(draft: Fixtures.draft(amount: 711.5, currency: "HKD",
                                               merchant: "明星海鮮酒家", category: rule),
                         ocrText: Fixtures.hongKong,
                         knownCategories: ["日用", "餐饮", "交通"],
                         ruleSuggestion: rule,
                         aiCategory: ai,
                         aiDateRaw: "none")
    }

    @Test("对调后：当前值标「你的规则」，AI 的原值必须以「AI 建议」出现在候选里")
    func aiValueBecomesACandidate() {
        let audit = swappedAudit()
        let cands = audit.candidates(.category)
        // 当前值（规则值）在第一位，且不再被误标成「AI」。
        #expect(cands.first?.value == "日用")
        #expect(cands.first?.evidenceZH == "你的规则")
        // AI 的原值降级为候选，证据写明来源 —— 用户看到的选项是「店改为 餐饮（AI 建议）」。
        let ai = cands.first { $0.value == "餐饮" }
        #expect(ai?.evidenceZH == "AI 建议")
    }

    @Test("对调后：旧的「与规则不一致」疑点不再触发（值已一致），换成对调说明")
    func oldMismatchSuspicionDoesNotFire() {
        let audit = swappedAudit()
        let reason = audit.suspicion(.category)?.reasonZH ?? ""
        // 「你以前把这家记成…」在对调后是语义矛盾（值已经就是规则值），不许再出现。
        #expect(!reason.contains("你以前把这家记成"))
        // 新疑点要说清「已按规则归类 + AI 的不同意见」。
        #expect(reason.contains("你的规则"))
        #expect(reason.contains("AI 建议"))
    }

    @Test("对调后分类必须亮点 —— 不亮的话「可选列表」根本不会把 AI 候选摆出来")
    func swappedCategoryIsOfferedInTheChoiceList() {
        let audit = swappedAudit()
        #expect(audit.isFlagged(.category))

        // 走真实的出题逻辑：这一轮摆出来的就该是分类，且第一个非当前候选是 AI 的原值。
        let draft = Fixtures.draft(amount: 711.5, currency: "HKD",
                                   merchant: "明星海鮮酒家", category: "日用")
        let token = DraftEditStore.shared.open(draft: draft, audit: audit)
        defer { DraftEditStore.shared.close(token) }
        let session = DraftEditStore.shared.session(token)!
        #expect(SmartLedgerImageIntent.fieldToOffer(session) == .category)
        let firstFix = audit.candidates(.category).first { $0.value != "日用" }
        #expect(firstFix?.value == "餐饮")
        #expect(firstFix?.evidenceZH == "AI 建议")
    }

    @Test("自愈链：用户点「AI 建议」候选 → touched → ruleIntent = upsert（覆盖错规则）")
    func clickingAISuggestionUpserts() {
        let draft = Fixtures.draft(amount: 711.5, currency: "HKD",
                                   merchant: "明星海鮮酒家", category: "日用")
        let token = DraftEditStore.shared.open(draft: draft, audit: swappedAudit())
        defer { DraftEditStore.shared.close(token) }

        DraftEditStore.shared.apply(token, field: .category, rawValue: "餐饮")
        #expect(DraftEditStore.shared.session(token)?.touched.contains(.category) == true)
        // upsert 会覆盖那条错规则（覆盖行为本身由 RuleMatchingTests 钉着）—— 自愈闭环。
        #expect(DraftEditStore.shared.ruleIntent(for: token) == .upsert)
    }

    @Test("不点候选直接保存 = learnIfAbsent：已有规则原样保留，AI 永远压不过规则")
    func keepingTheRuleLeavesRulesAlone() throws {
        // 会话层：什么都没动 → learnIfAbsent（不是 upsert —— 规则值是我们代填的，不算用户意图）。
        let draft = Fixtures.draft(amount: 711.5, currency: "HKD",
                                   merchant: "明星海鮮酒家", category: "日用")
        let token = DraftEditStore.shared.open(draft: draft, audit: swappedAudit())
        defer { DraftEditStore.shared.close(token) }
        #expect(DraftEditStore.shared.ruleIntent(for: token) == .learnIfAbsent)

        // 存储层：learnIfAbsent 撞上已有规则是 no-op —— 规则不会被 AI 的建议悄悄改写。
        // schema 用当前版本，理由同 RuleMatchingTests.makeManager。
        let schema = Schema(versionedSchema: StreetSchemaV1.self)
        let container = try ModelContainer(
            for: schema,
            configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        let m = TransactionManager(context: ModelContext(container))
        try m.upsertRule(merchant: "明星海鮮酒家", category: "日用")
        try m.learnRuleIfAbsent(merchant: "明星海鮮酒家", category: "餐饮")
        #expect(m.suggestCategory(for: "明星海鮮酒家") == "日用")
        #expect(m.allRules().count == 1)
    }

    @Test("规则未命中时行为不变：当前值仍标「AI」，没有多出来的候选和疑点")
    func noRuleMeansNoChange() {
        let audit = DraftAudit.audit(draft: Fixtures.draft(amount: 711.5, currency: "HKD",
                                                           merchant: "明星海鮮酒家", category: "餐饮"),
                                     ocrText: Fixtures.hongKong,
                                     knownCategories: ["餐饮", "日用"],
                                     ruleSuggestion: nil,
                                     aiCategory: "餐饮",
                                     aiDateRaw: "none")
        let cands = audit.candidates(.category)
        #expect(cands.first?.value == "餐饮")
        #expect(cands.first?.evidenceZH == "AI")
        #expect(!cands.contains { $0.evidenceZH == "AI 建议" })
        // 只剩「第一次记这家店」这个低于门槛的提示，分类不亮点、不打扰。
        #expect(!audit.isFlagged(.category))
    }

    @Test("AI 和规则一致时保持安静：无疑点、Tier 0，不多一次点击")
    func agreementStaysQuiet() {
        let audit = swappedAudit(rule: "餐饮", ai: "餐饮")
        #expect(audit.suspicion(.category) == nil)
        #expect(audit.tier == .zero)
    }

    @Test("AI 整条失败（分类是启发式的 Uncategorized）时，不造假的「AI 建议」候选")
    func heuristicDraftDoesNotFakeAISuggestion() {
        // intent 层在 aiFailure 时传 aiCategory: nil；就算漏传成 "Uncategorized"，
        // 候选采集的哨兵值过滤也要把它挡住 —— 两道防线都钉一下。
        let viaNil = swappedAudit(ai: nil)
        #expect(!viaNil.candidates(.category).contains { $0.evidenceZH == "AI 建议" })
        #expect(viaNil.suspicion(.category) == nil)

        let viaSentinel = swappedAudit(ai: "Uncategorized")
        #expect(!viaSentinel.candidates(.category).contains { $0.evidenceZH == "AI 建议" })
        #expect(viaSentinel.suspicion(.category) == nil)
    }
}

// MARK: - 会话校验

@MainActor
struct DraftEditStoreTests {

    @Test("坏值写不进草稿：卡片原样不动，而不是存下一个坏值")
    func rejectsInvalidValues() {
        let draft = Fixtures.draft(amount: 7.02)
        let audit = DraftAudit.audit(draft: draft, ocrText: Fixtures.aruba)
        let token = DraftEditStore.shared.open(draft: draft, audit: audit)
        defer { DraftEditStore.shared.close(token) }

        #expect(DraftEditStore.shared.apply(token, field: .amount, rawValue: "abc") == false)
        #expect(DraftEditStore.shared.apply(token, field: .amount, rawValue: "-5") == false)
        #expect(DraftEditStore.shared.apply(token, field: .currency, rawValue: "XX") == false)
        // 未来日期要被 parseAIDate 拒掉（OCR 把 2019 读成 2079 这类）。
        #expect(DraftEditStore.shared.apply(token, field: .date, rawValue: "2079-01-01") == false)
        // 原值必须没被改动。
        #expect(DraftEditStore.shared.session(token)?.draft.amount == 7.02)
        #expect(DraftEditStore.shared.session(token)?.touched.isEmpty == true)
    }

    @Test("交接之后会话上要留下标记，防止两条路径同时写库")
    func handOffIsRecorded() {
        let draft = Fixtures.draft(amount: 7.02)
        let audit = DraftAudit.audit(draft: draft, ocrText: Fixtures.aruba)
        let token = DraftEditStore.shared.open(draft: draft, audit: audit)
        defer { DraftEditStore.shared.close(token) }

        #expect(DraftEditStore.shared.session(token)?.handedOff == false)
        DraftEditStore.shared.markHandedOff(token)
        #expect(DraftEditStore.shared.session(token)?.handedOff == true)
    }

    @Test("改过的格子不再被反复提问 —— 否则「可选列表」会在同一格上无限打转")
    func doesNotReofferAFieldTheUserAlreadyFixed() {
        // 「可选列表」档每改一次就再问一轮（好让用户接着改下一格）。
        // 如果已经改过的格子还会被摆出来，用户就永远走不到「保存」。
        let draft = Fixtures.draft(amount: 168.0, currency: "HKD", category: "餐饮")
        let audit = DraftAudit.audit(draft: draft, ocrText: Fixtures.hongKong,
                                     knownCategories: ["餐饮"], ruleSuggestion: "餐饮")
        let token = DraftEditStore.shared.open(draft: draft, audit: audit)
        defer { DraftEditStore.shared.close(token) }

        // 金额被标可疑（總計 711.5 比 AI 抓的 168 更像总额），所以先问金额。
        #expect(SmartLedgerImageIntent.fieldToOffer(DraftEditStore.shared.session(token)!) == .amount)

        DraftEditStore.shared.apply(token, field: .amount, rawValue: "711.50")
        #expect(SmartLedgerImageIntent.fieldToOffer(DraftEditStore.shared.session(token)!) != .amount)
    }


}

// MARK: - 对话首行那句警告的生命周期（2026-08-11）
//
// `.list` 档每改一格就再问一轮，而 `audit` 是开会话时**一次算好的 `let`**：
// `DraftEditStore.apply` 只改 `draft`，`suspicions` 永不重算。于是「哪句警告还成立」
// 完全由 `touched` 决定 —— `fieldToOffer` 一直带着这条过滤，
// `SmartLedgerImageIntent.suspicionLine` 的**兜底那一支**曾经没有。
//
// 两个方向各钉一条，因为这条过滤是有代价的、加错了会把另一档的警告也抹掉：
//   ① 用户已经按候选改好的那一格 → 警告必须撤下（否则摘要写着 711.50、首行还在
//      劝你改成 711.50）；
//   ② 「金额可疑却一个候选都点不动」那一档（touched 恒为空）→ 警告必须留着，
//      那是它在整屏上唯一的落脚点。

@Suite("确认对话首行：改过的格子不再报警，没改过的照报")
@MainActor
struct ReasonLineAfterFixTests {

    @Test("按候选改好金额之后，首行退回「识别结果:」——警告不能比它描述的错误活得更久")
    func warningIsDroppedForAFieldTheUserAlreadyFixed() {
        // 香港酒家（A2 档）：AI 抓了一道菜的 168.00，原文「總計」那行是 711.5。
        let draft = Fixtures.draft(amount: 168.0, currency: "HKD", category: "餐饮")
        let audit = DraftAudit.audit(draft: draft, ocrText: Fixtures.hongKong,
                                     knownCategories: ["餐饮"], ruleSuggestion: "餐饮")
        let token = DraftEditStore.shared.open(draft: draft, audit: audit)
        defer { DraftEditStore.shared.close(token) }

        // 第 1 轮：金额可疑、候选点得动 —— 首行就是那句 A2 警告。
        let before = DraftEditStore.shared.session(token)!
        #expect(SmartLedgerImageIntent.fieldToOffer(before) == .amount)
        let line = SmartLedgerImageIntent.suspicionLine(before, lang: "zh-Hans")
        #expect(line.hasPrefix("⚠️ "))
        #expect(line.contains("711.50"), "首行说的就是「原文里那个更像总额的数」")

        // 用户点了「金额改为 711.50（總計）」。
        #expect(DraftEditStore.shared.apply(token, field: .amount, rawValue: "711.50"))
        let after = DraftEditStore.shared.session(token)!
        #expect(after.touched.contains(.amount))
        #expect(after.draft.amount == 711.50)

        // 第 2 轮：`fieldToOffer` 早就跳过金额了，兜底那一支也必须跳过 ——
        // 否则摘要里写着 HKD 711.50，首行还在说「總計那行是 711.50」，
        // 一句自相矛盾的警告配一个再也摆不出修正项的对话。
        #expect(SmartLedgerImageIntent.suspicionLine(after, lang: "zh-Hans") == "识别结果:")
        #expect(SmartLedgerImageIntent.suspicionLine(after, lang: "en") == "Scanned result:")
    }

    @Test("「金额可疑却无候选可点」那一档不受影响：没人改过它，警告照常挂着")
    func untouchedStuckFieldKeepsItsWarning() {
        // 上标便士被还原 + 整页只有一个金额 mention：金额亮着疑点，
        // 但候选表里只剩「当前」那一条 —— `fieldToOffer` 是 nil，全靠兜底那一支说话。
        let (text, restored) = DraftAudit.normalizeSuperscriptPrices("""
        Tesco
        Order Total\t£4228
        """)
        #expect(restored, "前提：这一页必须真的触发上标还原")
        let draft = Fixtures.draft(amount: 42.28, currency: "GBP",
                                   merchant: "Tesco", category: "交通")
        let audit = DraftAudit.audit(draft: draft, ocrText: text,
                                     knownCategories: ["交通"], ruleSuggestion: "交通",
                                     aiCategory: "交通", aiDateRaw: "none",
                                     superscriptRestored: restored, homeCurrency: "GBP")
        let token = DraftEditStore.shared.open(draft: draft, audit: audit)
        defer { DraftEditStore.shared.close(token) }
        let s = DraftEditStore.shared.session(token)!

        #expect(s.audit.suspicion(.amount)?.kind == .amountRestored)
        #expect(s.audit.candidates(.amount).map(\.value) == ["42.28"])   // 真的一个都点不动
        #expect(SmartLedgerImageIntent.fieldToOffer(s) == nil)
        #expect(SmartLedgerImageIntent.suspicionLine(s, lang: "zh-Hans").hasPrefix("⚠️ "))
    }
}

// MARK: - 1.1 叫法：分类 → 店（文案补充小表文101 / 文102）

/// 这一版的「分类」叫「店」（同一张确认框上 🏷️ 那一行印的就是店名）：截图记账确认列表里的候选行、
/// 上面那行 ⚠️ 都跟着用这个叫法。
struct ShopNamingInAuditCopyTests {

    @Test("分类来自 AI 建议 ⇒ ⚠️ 那行说「店是 AI 建议的」，候选行说「店改为 …」/ “Change shop to …”")
    func categoryDoubtIsCalledShop() throws {
        let sentence = LedgerSentenceDraft(merchant: "Other Shop", amount: 27, amountCandidateCount: 1,
                                           currency: "GBP", category: "Dining", categoryEvidence: .noEvidence)
        let audit = DraftAudit.audit(draft: sentence.transactionDraft(today: Date()),
                                     ocrText: "Other Shop £27", knownCategories: ["Dining"])
        let suspicion = try #require(audit.suspicion(.category))
        #expect(suspicion.kind == .noEvidence)
        #expect(suspicion.reason("zh-Hans") == "店是 AI 建议的，请确认。")
        #expect(suspicion.reason("en") == "This shop is an AI suggestion. Please confirm.")

        #expect(DraftField.category.label("zh-Hans") == "店")
        #expect(DraftField.category.label("en") == "Shop")
        #expect(ConfirmChoiceMenu.candidateTitle(field: .category, value: "吃饭",
                                         evidence: "（AI 建议）", lang: "zh-Hans")
                == "店改为 吃饭（AI 建议）")
        #expect(ConfirmChoiceMenu.candidateTitle(field: .category, value: "Food",
                                         evidence: " (AI suggested)", lang: "en")
                == "Change shop to Food (AI suggested)")
    }
}

// MARK: - 轮 17：AI 提取链路对抗审计的回归钉

/// 币种符号表的**子串失效**：缺席的长符号会被自己的后缀捞走，
/// 而失败态恰好是 `certain == true` —— 全链路唯一能把币种疑点压光的状态。
struct CurrencySymbolSubstringTests {

    @Test("CA$ 是加元不是澳元（含子串 A$）")
    func canadianDollarIsNotAustralian() {
        #expect(DraftAudit.currencyFromSymbols(in: "Total price\tCA$1,234.50") == ["CAD"])
    }

    @Test("退到裸 $ 的那一族各归各家：MX$ / NZ$ / R$ / S$")
    func compoundDollarMarksResolveToTheirOwnISO() {
        #expect(DraftAudit.currencyFromSymbols(in: "Total\tMX$1,234.50") == ["MXN"])
        #expect(DraftAudit.currencyFromSymbols(in: "Total\tNZ$1,234.50") == ["NZD"])
        #expect(DraftAudit.currencyFromSymbols(in: "Total\tR$1,234.50")  == ["BRL"])
        #expect(DraftAudit.currencyFromSymbols(in: "Total\tS$1,234.50")  == ["SGD"])
    }

    @Test("JP¥ 是日元、CN¥ 是人民币；裸 ¥ 的 CNY 硬默认一个字没动")
    func yenFamilyMarksAreDisambiguated() {
        #expect(DraftAudit.currencyFromSymbols(in: "Total\tJP¥1,234") == ["JPY"])
        #expect(DraftAudit.currencyFromSymbols(in: "Total\tCN¥1,234") == ["CNY"])
        #expect(DraftAudit.currencyFromSymbols(in: "合計\t¥1980") == ["CNY"])
    }

    @Test("表里原有的长符号照旧：HK$ / NT$ / US$ / A$ / C$")
    func existingCompoundMarksAreUntouched() {
        #expect(DraftAudit.currencyFromSymbols(in: "HK$711.50") == ["HKD"])
        #expect(DraftAudit.currencyFromSymbols(in: "NT$711")    == ["TWD"])
        #expect(DraftAudit.currencyFromSymbols(in: "US$711.50") == ["USD"])
        #expect(DraftAudit.currencyFromSymbols(in: "A$99.00")   == ["AUD"])
        #expect(DraftAudit.currencyFromSymbols(in: "C$99.00")   == ["CAD"])
    }

    @Test("端到端：Booking.com 的 CA$ 结账页不再把 AI 给的 CAD 改写成 AUD")
    func bookingComCheckoutKeepsCanadianDollars() {
        let text = "Booking.com\nTotal price\tCA$1,234.50"
        let decided = DraftAudit.decideCurrency(ocrText: text, aiCurrency: "CAD", homeCurrency: "GBP")
        #expect(decided.code == "CAD")
        #expect(decided.certain)
        let audit = DraftAudit.audit(draft: Fixtures.draft(amount: 1234.50, currency: decided.code,
                                                          merchant: "Booking.com", category: "旅行"),
                                     ocrText: text, aiDateRaw: "none",
                                     homeCurrency: "GBP", aiCurrency: "CAD")
        #expect(audit.candidates(.currency).map(\.value).first == "CAD")
    }
}

/// 轮 18：**同一个缺陷的第二次现形，这次是「两张表漂移」造成的。**
///
/// `4fc1bad` 把复合记号补进了 `DraftAudit.currencySymbolMap`，同批也补了
/// `WalletAmountParser.unambiguousMarks` —— 但补的是**两份手写清单**，内容不一样：
/// 钱包侧有 `SG$` 与九个非拉丁单字形，识别侧没有。于是识别侧继续把
/// `SG$1,234.50` 判成 **USD**、`₺1.234,56` 判成**无证据**。
/// 本轮把无歧义那一半合并成 `CurrencyMarks.unambiguous`（两边引用同一份），
/// 顺带按同一条纪律（「缺席的长记号会被自己的后缀捞走」）补进本机全区域实测抓到的三档。
struct SharedCurrencyMarkTableTests {

    @Test("⛔ 两条路必须引用同一份无歧义记号表 —— 这条红的时候多半是有人又抄了一份")
    func bothPathsShareTheSameUnambiguousTable() {
        // 识别侧 = 共享表 + 本链路的歧义兜底，共享表那一段必须逐条同序。
        let head = Array(DraftAudit.currencySymbolMap.prefix(CurrencyMarks.unambiguous.count))
        #expect(head.map(\.mark) == CurrencyMarks.unambiguous.map(\.mark))
        #expect(head.map(\.iso)  == CurrencyMarks.unambiguous.map(\.iso))
        // 歧义兜底只属于识别链路，⛔ 不许出现在共享表里（钱包侧对它们的纪律是弃权）。
        let shared = Set(CurrencyMarks.unambiguous.map(\.mark))
        for (mark, _) in DraftAudit.ambiguousFallbacks {
            #expect(!shared.contains(mark), "\(mark) 是有歧义的，不该进共享表")
        }
    }

    @Test("SG$ 是新元不是美元（表里一个短记号都不含 → 从前退到表尾裸 $）")
    func singaporeCompoundMarkIsNotUSD() {
        #expect(DraftAudit.currencyFromSymbols(in: "Total\tSG$1,234.50") == ["SGD"])
        #expect((try? WalletAmountParser.parse("SG$1,234.50"))?.inferredCurrency == "SGD")
    }

    @Test("EC$ / WS$ / BS$：被表里已有的 C$ / S$ 捞走的三档（本机全区域渲染实测）")
    func longerMarksAreNotShadowedByShorterOnes() {
        // EC$ = 东加勒比元，本机实测 256 个区域都这么渲染；从前判成 CAD。
        #expect(DraftAudit.currencyFromSymbols(in: "TOTAL\tEC$45.00") == ["XCD"])
        // WS$ = 萨摩亚塔拉（en_WS）、BS$ = 巴哈马元（sv 系）；从前双双判成 SGD。
        #expect(DraftAudit.currencyFromSymbols(in: "TOTAL\tWS$45.00") == ["WST"])
        #expect(DraftAudit.currencyFromSymbols(in: "Summa\tBS$45.00") == ["BSD"])
        // 反向对称面：短的那两个照旧归自己。
        #expect(DraftAudit.currencyFromSymbols(in: "TOTAL\tC$45.00") == ["CAD"])
        #expect(DraftAudit.currencyFromSymbols(in: "TOTAL\tS$45.00") == ["SGD"])
    }

    @Test("九个非拉丁单字形：识别侧从「无证据」变成有证据（钱包侧与 lineLooksMonetary 早就认得）")
    func nonLatinGlyphsNowCountAsEvidence() {
        let cases = [("₺1.234,56", "TRY"), ("₹1,234.50", "INR"), ("₫12.000", "VND"),
                     ("₱1,234.50", "PHP"), ("฿1,234.50", "THB"), ("₪1,234.50", "ILS"),
                     ("₴1,234.50", "UAH"), ("₦1,234.50", "NGN"), ("₸1,234.50", "KZT")]
        for (text, iso) in cases {
            #expect(DraftAudit.currencyFromSymbols(in: "TOPLAM\t" + text) == [iso], "\(text)")
            // 同一批字形在同一个文件的噪音闸门里本来就认得 —— 那是当初的第三份副本。
            #expect(DraftAudit.lineLooksMonetary(text), "\(text) 该被判成货币行")
        }
    }

    @Test("⛔ 三条没动的纪律（各自另有测试钉着，这里只做合并后的回归）")
    func ambiguousFallbacksAreUnchanged() {
        #expect(DraftAudit.currencyFromSymbols(in: "Total $12.34") == ["USD"])   // 裸 $ 仍默认 USD
        #expect(DraftAudit.currencyFromSymbols(in: "合计 ¥1980") == ["CNY"])      // 裸 ¥ 仍硬默认 CNY
        #expect(DraftAudit.currencyFromSymbols(in: "SUMA 8,27 zł") == ["PLN"])
        #expect(DraftAudit.currencyFromSymbols(in: "Total CHF 12.50") == ["CHF"])
        #expect(DraftAudit.currencyFromSymbols(in: "Celkem 1 234,50 Kč") == ["CZK"])
        // 钱包侧对同一批记号的纪律**相反**：弃权，把裁定权交还给调用方的币种优先级。
        #expect((try? WalletAmountParser.parse("$12.34"))?.inferredCurrency == nil)
        #expect((try? WalletAmountParser.parse("¥1980"))?.inferredCurrency == nil)
    }

    @Test("⛔ 同长记号之间按表内顺序，别退化成标准库的不稳定排序（heuristicDraft 取 .first）")
    func sameLengthMarksKeepTableOrder() {
        // £ 与 € 同为一个字形；£ 在表里靠前，所以冲突页上 GBP 必须恒排第一
        // —— 顺序有消费点：`heuristicDraft` 的币种就是取 `.first`。
        #expect(DraftAudit.currencyFromSymbols(in: "Subtotal £40.00\nTotal €50.00") == ["GBP", "EUR"])
        #expect(DraftAudit.currencyFromSymbols(in: "Total €50.00\nSubtotal £40.00") == ["GBP", "EUR"])
    }
}

/// 千分位空格的字符类：`parseMoney` 一直剥不间断空格，`moneyMentions` 的正则却只有
/// 两个 **ASCII** 空格 —— 「一个判据两个副本」的第 N 次现形。
struct NoBreakSpaceThousandsTests {

    @Test("NBSP / NNBSP / 窄空格做千分位都读成 1234.56，不再被劈成 234.56")
    func nonBreakingThousandsSeparatorsParse() {
        for sep in ["\u{0020}", "\u{00A0}", "\u{202F}", "\u{2009}"] {
            let text = "TOTAL\t1\(sep)234,56"
            #expect(DraftAudit.moneyMentions(in: text).map(\.value) == [1234.56],
                    "分隔符 U+\(String(format: "%04X", sep.unicodeScalars.first!.value)) 应解析成 1234.56")
        }
    }

    @Test("parseMoney 单独喂窄不间断空格也不返回 nil")
    func parseMoneyStripsNarrowNoBreakSpace() {
        #expect(DraftAudit.parseMoney("1\u{202F}234,56") == 1234.56)
        #expect(DraftAudit.parseMoney("1\u{00A0}234,56") == 1234.56)
    }
}

/// 财政 QR 铁证：`currentIsTotalish` 短路让整条通道在**它自己的目标场景**上零输出。
struct IroncladTotalSuspicionTests {

    /// OCR 把 `TOTAL 61,00` 读成 `81,00`，AI 照 prompt 选了 TOTAL 那一行。
    private static let misreadTotal = """
    SUPERMERCADO
    Pao\t1,20
    Leite\t2,40
    TOTAL\t81,00
    """

    @Test("铁证 ≠ 主读且主读落在总额行上：照样亮疑点（从前一句都不说）")
    func ironcladBeatsTheTotalishShortCircuit() {
        let mentions = DraftAudit.merging(ironcladTotal: 61.00,
                                          into: DraftAudit.moneyMentions(in: Self.misreadTotal))
        let better = DraftAudit.betterLabelledTotal(mentions: mentions, current: 81.00)
        #expect(better?.value == 61.00)
        #expect(better?.isIronclad == true)
    }

    @Test("端到端：疑点亮起来、focus 落在金额、候选里有 61.00")
    func misreadTotalIsFlaggedEndToEnd() {
        let audit = DraftAudit.audit(
            draft: Fixtures.draft(amount: 81.00, currency: "EUR", merchant: "Supermercado", category: "日用"),
            ocrText: Self.misreadTotal, aiDateRaw: "none",
            homeCurrency: "GBP", aiCurrency: "EUR", ironcladTotal: 61.00)
        #expect(audit.isFlagged(.amount))
        #expect(audit.focus == .amount)
        #expect(audit.suspicion(.amount)?.kind == .amountBetterTotal)
        // 铁证专用措辞：纸面上没有一行叫 QR。
        #expect(audit.suspicion(.amount)?.reason("zh-Hans").contains("财政 QR") == true)
        #expect(audit.candidates(.amount).map(\.value).contains("61.00"))
    }

    @Test("铁证比主读**小**时也说得出来（老写法的 `> current` 只朝上看）")
    func ironcladSmallerThanCurrentStillSurfaces() {
        let text = "SHOP\nItem\t120,00\n"
        let mentions = DraftAudit.merging(ironcladTotal: 12.00,
                                          into: DraftAudit.moneyMentions(in: text))
        #expect(DraftAudit.betterLabelledTotal(mentions: mentions, current: 120.00)?.value == 12.00)
    }

    /// ⚠️ 这条测试在 2026-08-15（§7-32 窄开）被**改写**过一次，理由如实记在这里：
    /// 它原来钉的样本是 `TOTAL 45.00` / `AMOUNT PAID 20.00`，也就是「两个不同值的
    /// 总额级标签」——而 PM 拍板要开的正是那一档。留着旧样本 = 拿测试钉死一条已被
    /// 推翻的裁定。现在它钉的是**真正仍然短路**的那一档：当前值只落在
    /// 「总额级但被判成诱饵」的行上（促销/礼品卡行含 `TOTAL` 字样）。
    @Test("⛔ 窄开只到「两个都是非诱饵总额」：当前值落在诱饵型总额行上时仍然沉默")
    func totalishDecoyLinesStayQuiet() {
        // `TOTAL GIFT CARD ⇥ 40.00`：标签含 TOTAL → isTotalish，
        // 整行含 `GIFT CARD`（promoLineKeywords）→ isDecoy。AI 选了它。
        let text = "SHOP\nTOTAL\t45.00\nTOTAL GIFT CARD\t40.00"
        let mentions = DraftAudit.moneyMentions(in: text)
        let picked = mentions.first { abs($0.value - 40.00) < 0.005 }
        #expect(picked?.isTotalish == true)      // 判据前提：它确实被算成总额级
        #expect(picked?.isDecoy == true)         // 且确实被判成诱饵
        #expect(DraftAudit.betterLabelledTotal(mentions: mentions, current: 40.00) == nil)
    }

    @Test("铁证 == 主读时仍然沉默（merging 打标合并，没有第二条 mention）")
    func ironcladEqualToCurrentStaysQuiet() {
        let text = "SHOP\nTOTAL\t61,00"
        let mentions = DraftAudit.merging(ironcladTotal: 61.00, into: DraftAudit.moneyMentions(in: text))
        #expect(DraftAudit.betterLabelledTotal(mentions: mentions, current: 61.00) == nil)
    }
}

/// §7-32 的窄开：**同一页两个不同值的总额级标签、AI 选了较小的那个**。
/// 老行为是 `currentIsTotalish` 短路 → 一个字都不说，而少记的钱没有任何信号。
struct TwoLabelledTotalsTests {

    /// `TOTAL 45.00` / `AMOUNT PAID 20.00`：两条都是非诱饵的总额级标签。
    private static let twoTotals = "SHOP\nTOTAL\t45.00\nAMOUNT PAID\t20.00"

    @Test("该报的报：两个总额级标签值不同 → 指向更大的那个")
    func flagsTheBiggerLabelledTotal() {
        let mentions = DraftAudit.moneyMentions(in: Self.twoTotals)
        let better = DraftAudit.betterLabelledTotal(mentions: mentions, current: 20.00)
        #expect(better?.value == 45.00)
        #expect(better?.isIronclad != true)      // 走的是非铁证那一支
    }

    @Test("端到端：疑点亮起、focus 落在金额、45.00 在候选里")
    func surfacesEndToEnd() {
        let audit = DraftAudit.audit(
            draft: Fixtures.draft(amount: 20.00, currency: "GBP", merchant: "Shop", category: "购物"),
            ocrText: Self.twoTotals, aiDateRaw: "none")
        #expect(audit.isFlagged(.amount))
        #expect(audit.focus == .amount)
        #expect(audit.suspicion(.amount)?.kind == .amountBetterTotal)
        #expect(audit.candidates(.amount).map(\.value).contains("45.00"))
        // 点名的是**被指向的那一行**（更大的那个总额级标签）及它的值 ——
        // 不是当前值那一行，也不是 App 自己编的词。
        #expect(audit.suspicion(.amount)?.reasonZH == "小票上「TOTAL」那行是 45.00")
    }

    @Test("⛔ 铁证仍然压过窄开：AI 选中财政 QR 的值时，读错的 TOTAL 不许来劝")
    func ironcladValueIsNeverSecondGuessed() {
        // OCR 把 TOTAL 读成 75.01，QR 说 15.01，AI 选中了 15.01。
        let text = "PADARIA\nPAO\t1.20\nTOTAL\t75.01"
        let mentions = DraftAudit.merging(ironcladTotal: 15.01,
                                          into: DraftAudit.moneyMentions(in: text))
        #expect(DraftAudit.betterLabelledTotal(mentions: mentions, current: 15.01) == nil)
    }

    @Test("⛔ 窄开这一支不认补读：低置信度的第二读不许推翻落在总额行上的主读")
    func auxiliaryReadsDoNotOpenTheShortCircuit() {
        let primary = DraftAudit.moneyMentions(in: "SHOP\nTOTAL\t20.00")
        let aux = DraftAudit.auxiliaryMentions(primary: primary, auxTexts: ["TOTAL\t45.00"])
        #expect(aux.first?.isAuxiliary == true, "前提：45.00 只在补读通道里")
        #expect(DraftAudit.betterLabelledTotal(mentions: primary + aux, current: 20.00) == nil)
        // 反面：同一个 45.00 出现在**主读**里时照常报（窄开的目标形态）。
        let bothPrimary = DraftAudit.moneyMentions(in: "SHOP\nTOTAL\t20.00\nAMOUNT PAID\t45.00")
        #expect(DraftAudit.betterLabelledTotal(mentions: bothPrimary, current: 20.00)?.value == 45.00)
    }

    @Test("不该报的仍不报 ①：AI 选了较大的那个（两个总额级标签，选对了）")
    func picksTheBiggerOneQuietly() {
        let mentions = DraftAudit.moneyMentions(in: Self.twoTotals)
        #expect(DraftAudit.betterLabelledTotal(mentions: mentions, current: 45.00) == nil)
    }

    @Test("不该报的仍不报 ②：只有一个总额级标签，AI 选中了它")
    func singleTotalStaysQuiet() {
        // 行项目 88.00 比总额小；`合共` 是刻意压制的诱饵（香港服务费前小计）。
        let mentions = DraftAudit.moneyMentions(in: Fixtures.hongKong)
        #expect(DraftAudit.betterLabelledTotal(mentions: mentions, current: 711.5) == nil)
    }

    @Test("不该报的仍不报 ③：两个总额级标签同值（TOTAAL / PIN Betaling 那种重复）")
    func equalTotalsStayQuiet() {
        let mentions = DraftAudit.moneyMentions(in: Fixtures.netherlands)
        #expect(DraftAudit.betterLabelledTotal(mentions: mentions, current: 14.21) == nil)
    }
}

/// §7-31：3 位小数币种（BHD/KWD/OMR/TND/JOD/LYD）上 `12.500` 的两种读法差 1000 倍。
/// 修法是**事后重解释**：值不动、加候选、亮疑点；`parseMoney` 的通用判据一个字没改。
struct ThreeDecimalCurrencyTests {

    /// 巴林小票：`TOTAL 12.500` = 12 第纳尔 500 菲尔，`parseMoney` 读成 12500。
    private static let bahrain = """
    AL JAZIRA SUPERMARKET
    Milk\t0.750
    Bread\t0.450
    TOTAL\t12.500
    """

    @Test("⛔ parseMoney 的通用判据一个字没改（币种前移会塌掉 anyOf 不变量）")
    func parseMoneyIsUntouched() {
        #expect(DraftAudit.parseMoney("12.500") == 12500)
        #expect(DraftAudit.parseMoney("12,500") == 12500)
    }

    @Test("BHD 小票：卡片出 12.50 候选且亮疑点")
    func bahrainReceiptOffersTheDividedReading() {
        let audit = DraftAudit.audit(
            draft: Fixtures.draft(amount: 12500, currency: "BHD", merchant: "Al Jazira", category: "日用"),
            ocrText: Self.bahrain, aiDateRaw: "none")
        #expect(audit.isFlagged(.amount))
        #expect(audit.focus == .amount)
        #expect(audit.suspicion(.amount)?.kind == .amountMinorUnits)
        #expect(audit.candidates(.amount).map(\.value).contains("12.50"))
        // 疑点点名的是**票面上那一串**，外加币种代码（都与语言无关）。
        let zh = audit.suspicion(.amount)?.reason("zh-Hans") ?? ""
        #expect(zh.contains("BHD"))
        #expect(zh.contains("12.500"))
        // 当前值仍在第一位、值本身一个字没改（绝不静默改写）。
        #expect(audit.candidates(.amount).first?.value == "12500.00")
    }

    @Test("⛔ GBP 的同一形态不受扰：12.500 就是一万二千五")
    func gbpIsUnaffected() {
        let text = "SHOP\nTOTAL\t12.500"
        let audit = DraftAudit.audit(
            draft: Fixtures.draft(amount: 12500, currency: "GBP", merchant: "Shop", category: "购物"),
            ocrText: text, aiDateRaw: "none")
        #expect(audit.suspicion(.amount)?.kind != .amountMinorUnits)
        #expect(!audit.candidates(.amount).map(\.value).contains("12.50"))
    }

    @Test("判据本体：只在「3 位小数币种 + 最后一个分隔符后恰好 3 位」时成立")
    func theSharedPredicate() {
        #expect(MinorUnitReading.trailingGroupIsDecimal(token: "12.500", minorUnits: 3))
        #expect(MinorUnitReading.trailingGroupIsDecimal(token: "12,345.678", minorUnits: 3))
        // 2 位 / 0 位小数币种：不成立。
        #expect(!MinorUnitReading.trailingGroupIsDecimal(token: "12.500", minorUnits: 2))
        #expect(!MinorUnitReading.trailingGroupIsDecimal(token: "12.500", minorUnits: 0))
        // 认不出币种：不引入新猜测。
        #expect(!MinorUnitReading.trailingGroupIsDecimal(token: "12.500", minorUnits: nil))
        // 同种分隔符出现多次 = 铁定的千分位串。
        #expect(!MinorUnitReading.trailingGroupIsDecimal(token: "1.234.567", minorUnits: 3))
        // 后面不是 3 位。
        #expect(!MinorUnitReading.trailingGroupIsDecimal(token: "12.50", minorUnits: 3))
        #expect(!MinorUnitReading.trailingGroupIsDecimal(token: "1234", minorUnits: 3))
    }

    @Test("位数从 ICU 实测，不是手写名单：六个 3 位小数币种全在")
    func threeDecimalFamilyComesFromICU() {
        for code in ["BHD", "KWD", "OMR", "TND", "JOD", "LYD"] {
            #expect(MoneyRounding.minorUnits(code) == 3, "\(code) 应是 3 位小数")
        }
        #expect(MoneyRounding.minorUnits("GBP") == 2)
        #expect(MoneyRounding.minorUnits("JPY") == 0)
    }

    @Test("2 位小数表达不了时**不摆胶囊**（宁可少一颗候选，也不静默截掉一位）")
    func inexactAlternativeGetsNoChip() {
        let text = "SOUQ\nTOTAL\t12.345"
        let audit = DraftAudit.audit(
            draft: Fixtures.draft(amount: 12345, currency: "KWD", merchant: "Souq", category: "日用"),
            ocrText: text, aiDateRaw: "none")
        // 疑点照亮，并且说的是**3 位小数**的那个数（12.345，不是被压成的 12.35）。
        #expect(audit.suspicion(.amount)?.kind == .amountMinorUnits)
        #expect(audit.suspicion(.amount)?.reason("en").contains("12.345") == true)
        #expect(!audit.candidates(.amount).map(\.value).contains("12.35"))
        // 候选只剩当前值 → amountStuck → Tier 2（主推「在 App 里改」）。
        #expect(audit.tier == .two)
    }
}

/// `amountChoices` 的 20 个名额从前把铁证挤出模型的 anyOf。
struct AmountChoiceIroncladSlotTests {

    private static func receipt(lineItems n: Int) -> String {
        var lines = ["SUPERMERCADO"]
        for i in 1...n { lines.append("Item \(i)\t\(String(format: "%.2f", 1.0 + Double(i) * 0.13))") }
        lines.append("TOTAL\t81,00")
        return lines.joined(separator: "\n")
    }

    @Test("22 行行项目的小票：铁证仍在 anyOf 里，且总数不超 20")
    func ironcladSurvivesALongReceipt() {
        let choices = TransactionAIAnalyzer.amountChoices(in: Self.receipt(lineItems: 22),
                                                          ironcladTotal: 61.00)
        #expect(choices.contains("61.00"))
        #expect(choices.count <= 20)
    }

    @Test("从 19 行起从前就丢：临界点两侧都要在")
    func ironcladSurvivesAtTheOldBreakingPoint() {
        for n in [18, 19, 20] {
            let choices = TransactionAIAnalyzer.amountChoices(in: Self.receipt(lineItems: n),
                                                              ironcladTotal: 61.00)
            #expect(choices.contains("61.00"), "行项目 \(n) 条时铁证不该被截掉")
        }
    }

    @Test("没有铁证时行为逐字不变（20 上限本身没动）")
    func withoutIroncladNothingChanges() {
        let choices = TransactionAIAnalyzer.amountChoices(in: Self.receipt(lineItems: 22))
        #expect(choices.count == 20)
        #expect(!choices.contains("61.00"))
    }
}

/// 两位年日期：从前 `printedDates` 硬要求 4 位年 → 接地校验丢掉 AI 的正确日期 →
/// 静默落「今天」，而且一句疑点都不亮。
struct TwoDigitYearDateTests {

    @Test("欧陆 POS 的两位年版式全部读得出来")
    func twoDigitYearsAreParsed() {
        #expect(DraftAudit.printedDates(in: "Data: 15/08/25 14:32") == ["2025-08-15"])
        #expect(DraftAudit.printedDates(in: "DATUM 15-08-25") == ["2025-08-15"])
        #expect(DraftAudit.printedDates(in: "15.08.25") == ["2025-08-15"])
    }

    @Test("日在前读不通时才换月在前：08/15/2025 与 8/15/25")
    func monthFirstIsOnlyAFallback() {
        #expect(DraftAudit.printedDates(in: "Date: 08/15/2025") == ["2025-08-15"])
        #expect(DraftAudit.printedDates(in: "8/15/25") == ["2025-08-15"])
        // 两边都读得通 → 一律日在前（05/08 = 8 月 5 日，不猜）。
        #expect(DraftAudit.printedDates(in: "05/08/2025") == ["2025-08-05"])
    }

    @Test("⛔ 四位年不许被两位年的正则先吃掉前两位")
    func fourDigitYearsAreNotEatenByTheTwoDigitPattern() {
        #expect(DraftAudit.printedDates(in: "15/08/2025") == ["2025-08-15"])
        #expect(!DraftAudit.printedDates(in: "15/08/2025").contains("2020-08-15"))
    }

    @Test("接地：两位年的小票上，AI 的正确日期不再被当成编的丢掉")
    func twoDigitYearDatesAreGrounded() {
        let text = "LOJA\nData: 15/08/25 14:32\nTOTAL\t12,34"
        #expect(DraftAudit.isDateGrounded("2025-08-15", in: text))
        let audit = DraftAudit.audit(draft: Fixtures.draft(amount: 12.34, currency: "EUR"),
                                     ocrText: text, aiDateRaw: "2025-08-15",
                                     homeCurrency: "GBP", aiCurrency: "EUR")
        #expect(audit.candidates(.date).map(\.value).contains("2025-08-15"))
    }

    @Test("上限从 4 抬到 12：第 5 条以后的日期不再判不接地")
    func theDateCapNoLongerSwallowsLaterLines() {
        let statement = (1...5).map { "2025-0\($0)-0\($0)" }.joined(separator: "\n") + "\n15 Aug 2025"
        #expect(DraftAudit.isDateGrounded("2025-05-05", in: statement))
        #expect(DraftAudit.isDateGrounded("2025-08-15", in: statement))
    }
}

/// 拒绝闸门误拒真付款页：判据建在两张不完整的白名单上。
struct NonPaymentGateFalseRejectTests {

    @Test("土耳其 / 越南的真付款页不再被判成系统 UI 污染")
    func realPaymentPagesInOtherMarketsPass() {
        #expect(DraftAudit.nonPaymentCaptureReason(
            ocrText: "Turkcell 5G 87%\nÖdeme Başarılı\nTOPLAM\t1234 TL") == nil)
        #expect(DraftAudit.nonPaymentCaptureReason(
            ocrText: "Viettel 5G 78%\nThanh toán thành công\nSố tiền\t12000 ₫") == nil)
    }

    @Test("对照组：英 / 日的真付款页照旧放行")
    func homeMarketPagesStillPass() {
        #expect(DraftAudit.nonPaymentCaptureReason(ocrText: "EE 5G 87%\nPayment successful\nTotal £12.34") == nil)
        #expect(DraftAudit.nonPaymentCaptureReason(ocrText: "docomo 5G 87%\n支払い完了\n合計 ¥1980") == nil)
    }

    @Test("⛔ 宽判据只给拒绝闸门用：噪音闸门不许认多字母缩写")
    func theWideCriterionNeverLeaksIntoTheNoiseGate() {
        // `BOTTLE` 含 TL、`CONFIRM` 含 RM、`CADBURY` 含 CAD —— 这些行里的裸整数
        // 一旦拿到进场券，就是 §0.10 记的 cc-overlay 翻车模式。
        for line in ["BOTTLE 2", "CONFIRM 3", "CADBURY 4", "PANTRY 5"] {
            #expect(!DraftAudit.lineLooksMonetary(line), "\(line) 不该被判成货币行")
            #expect(DraftAudit.moneyMentions(in: line).isEmpty, "\(line) 里的裸整数不该进 mention")
        }
        // 而拒绝闸门那一份认得它们（方向相反，宁可漏拒）。
        #expect(DraftAudit.lineHasWideCurrencyEvidence("TOPLAM\t1234 TL"))
    }

    @Test("真·系统 UI 截图照旧被拒（闸门没被放宽到失效）")
    func actualSystemUICapturesAreStillRejected() {
        #expect(DraftAudit.nonPaymentCaptureReason(
            ocrText: "EE 5G 87%\n蓝牙\n飞行模式\n100") != nil)
    }
}

/// 0 元草稿：零疑点 + 按钮写「保存 0.00」+ 点下去必抛红条。
struct ZeroAmountDraftTests {

    private static let balancePage = "Barclays\nAvailable balance\t£1,234.56"

    @Test("前提：这一页确实只凑得出 0 元草稿（诱饵标签把唯一的金额挡掉了）")
    func theHeuristicReallyProducesZero() {
        #expect(DraftAudit.heuristicDraft(ocrText: Self.balancePage, fallbackCurrency: "GBP").amount == 0)
    }

    @Test("0 元必亮满分疑点：它不是「可能错」，是 TransactionManager 一定拒收")
    func zeroAmountAlwaysRaisesASuspicion() {
        let draft = DraftAudit.heuristicDraft(ocrText: Self.balancePage, fallbackCurrency: "GBP")
        let audit = DraftAudit.audit(draft: draft, ocrText: Self.balancePage,
                                     aiFailed: true, homeCurrency: "GBP", aiCurrency: "GBP")
        #expect(audit.isFlagged(.amount))
        #expect(audit.focus == .amount)
        // 候选条不能是死的：这一档放行诱饵，屏幕上唯一那个数得摆出来。
        #expect(audit.candidates(.amount).map(\.value) == ["0.00", "1234.56"])
    }

    @Test("⛔ 放行诱饵只限 0 元这一档：阿鲁巴的 Cash 10.00 照旧不进候选")
    func decoysStillNeverEnterNormalDrafts() {
        let audit = DraftAudit.audit(draft: Fixtures.draft(amount: 7.02, currency: "AWG"),
                                     ocrText: Fixtures.aruba, aiDateRaw: "none", homeCurrency: "GBP")
        #expect(!audit.candidates(.amount).map(\.value).contains("10.00"))
        #expect(!audit.candidates(.amount).map(\.value).contains("2.98"))
    }
}
