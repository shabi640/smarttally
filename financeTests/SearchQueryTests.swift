//
//  SearchQueryTests.swift
//  financeTests
//
//  组合搜索的解析与判定核（Services/SearchQuery.swift）。
//  起因:用户点名「18 amazon」「200 august」—— 搜索框此前把整串输入当**一个**子串去找,
//  这类查询永远查无此人。这里钉死三件事:
//  ① 语义:空白切 token、token 之间 AND、token 内多解释 OR;
//  ② 单 token 的既有两条解释(金额 + 文字)与 `AmountSearch` 逐一 parity,零回归;
//  ③ 谓词侧的网**永远是结果集的超集**(`predicateNetContains` 那条不变式)——
//     漏行是这套两层结构唯一会静默出错的方式,而且它在屏幕上看不出来。
//

import Foundation
import Testing
@testable import finance

struct SearchQueryTests {

    // MARK: - 夹具

    /// 与 AmountSearchTests 同一张表:1 GBP = 1/0.855 ≈ 1.16959 EUR,
    /// 16.06 GBP × 1.16959 = 18.7836… → round 18.78。
    private let table = ExchangeRateTable(base: "EUR", day: "2026-08-11", quoteDate: nil,
                                          rates: ["EUR": 1.0, "GBP": 0.855])

    /// 固定日历(格里高利 + UTC):月份判定与年份区间都跟时区走,
    /// 不钉死时区的话这些断言会在不同机器上给出不同答案。
    private static let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(secondsFromGMT: 0)!
        return c
    }()

    private func day(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12) -> Date {
        Self.cal.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
    }

    private func q(_ raw: String,
                   table: ExchangeRateTable? = nil,
                   candidates: [String] = ["GBP", "EUR"]) -> SearchQuery? {
        SearchQuery.parse(raw: raw,
                          home: "EUR",
                          candidateCurrencies: candidates,
                          table: table ?? self.table,
                          calendar: Self.cal)
    }

    /// 一行账。字段与 `Transaction` 对齐,少写一堆参数名。
    private struct Row {
        var merchant: String
        var category: String = "Shopping"
        var amount: Double
        var currency: String = "GBP"
        var date: Date
        /// 备注(V4)。nil = 这一笔没有备注(库里 nil 与空串不并存,见
        /// `TransactionManager.normalizedNote`)。
        var note: String? = nil
    }

    private func hit(_ query: SearchQuery, _ row: Row) -> Bool {
        query.matches(merchant: row.merchant, category: row.category,
                      amount: row.amount, currency: row.currency, date: row.date,
                      note: row.note)
    }

    /// **谓词的 Swift 复刻**(与 INTEGRATION.md 给 SearchResultsView 的 `#Predicate`
    /// 逐条对应)。用来断言「网 ⊇ 结果集」—— 这套两层结构唯一会静默出错的方式就是漏行。
    private func predicateNetContains(_ query: SearchQuery, _ row: Row) -> Bool {
        let hints = query.predicateHints
        // 锚是月份 token 时谓词退化成「全时间全捞」,网 = 所有行。
        guard hints.isNetExpressible else { return true }
        if row.merchant.localizedStandardContains(hints.anchorText)
            || row.category.localizedStandardContains(hints.anchorText) { return true }
        // ⚠️ 备注这一维在谓词里**只表达成「这一行有备注」**(`t.note != nil`)——
        // 精确子串判定进不了 `#Predicate`(两种写法一个运行时崩、一个爆类型检查预算,
        // 三次实测写在 `Services/SearchQuery.swift` 文件头)。所以这里也必须只判有无:
        // 复刻得比生产谓词严,这条不变式就会给出假绿。
        if row.note != nil { return true }
        if let band = hints.anchorBand {
            if row.amount >= band.lo && row.amount < band.hi { return true }
            if row.amount > -band.hi && row.amount <= -band.lo { return true }
        }
        if let dates = hints.anchorDateBand {
            if row.date >= dates.lo && row.date < dates.hi { return true }
        }
        return false
    }

    // MARK: - 1. 用户点名的两个原案

    @Test("「18 amazon」:命中显示 ≈€18,78 的那笔 Amazon,不命中同价的 Tesco、也不命中别价的 Amazon")
    func compoundAmountPlusMerchant() {
        let s = try! #require(q("18 amazon"))
        #expect(hit(s, Row(merchant: "Amazon UK", amount: 16.06, date: day(2026, 8, 3))))
        #expect(hit(s, Row(merchant: "Amazon.de", amount: 18.40, currency: "EUR",
                           date: day(2026, 3, 3))))
        #expect(!hit(s, Row(merchant: "Tesco", amount: 16.06, date: day(2026, 8, 3))))
        #expect(!hit(s, Row(merchant: "Amazon UK", amount: 55.00, date: day(2026, 8, 3))))
    }

    @Test("token 顺序不影响结果:「amazon 18」与「18 amazon」同解")
    func tokenOrderDoesNotMatter() {
        let a = try! #require(q("18 amazon"))
        let b = try! #require(q("amazon 18"))
        let row = Row(merchant: "Amazon UK", amount: 16.06, date: day(2026, 8, 3))
        #expect(hit(a, row) == hit(b, row))
        #expect(hit(b, row))
    }

    @Test("「200 august」:只中八月那笔 200,月份错或金额错都不中")
    func compoundAmountPlusMonth() {
        let s = try! #require(q("200 august"))
        #expect(hit(s, Row(merchant: "Ryanair", amount: 200, currency: "EUR",
                           date: day(2026, 8, 3))))
        #expect(hit(s, Row(merchant: "Ryanair", amount: 200, currency: "EUR",
                           date: day(2021, 8, 30))))       // 任意年份的八月
        #expect(!hit(s, Row(merchant: "Ryanair", amount: 200, currency: "EUR",
                            date: day(2026, 3, 3))))
        #expect(!hit(s, Row(merchant: "Ryanair", amount: 55, currency: "EUR",
                            date: day(2026, 8, 3))))
    }

    // MARK: - 2. 月份 / 年份

    @Test("「aug 2025」= 那年那月:2025 年 8 月中,同月不同年、同年不同月都不中")
    func monthPlusYearNarrowsToThatMonth() {
        let s = try! #require(q("aug 2025"))
        #expect(hit(s, Row(merchant: "Tesco", amount: 12, date: day(2025, 8, 5))))
        #expect(!hit(s, Row(merchant: "Tesco", amount: 12, date: day(2024, 8, 5))))
        #expect(!hit(s, Row(merchant: "Tesco", amount: 12, date: day(2025, 9, 5))))
    }

    @Test("「八月」「8月」「august」「AUG」四种写法同解,且跨全部年份")
    func chineseAndEnglishMonthFormsAgree() {
        let rows = [Row(merchant: "Tesco", amount: 12, date: day(2021, 8, 1)),
                    Row(merchant: "Tesco", amount: 12, date: day(2026, 8, 31, 23)),
                    Row(merchant: "Tesco", amount: 12, date: day(2026, 7, 31, 23))]
        for form in ["八月", "8月", "august", "AUG"] {
            let s = try! #require(q(form))
            #expect(hit(s, rows[0]), "\(form) 应命中 2021-08")
            #expect(hit(s, rows[1]), "\(form) 应命中 2026-08 月末")
            #expect(!hit(s, rows[2]), "\(form) 不该命中 7 月")
        }
    }

    @Test("「十二月」「12月」「december」「dec」同解 = 12 月")
    func decemberForms() {
        for form in ["十二月", "12月", "december", "dec", "DEC"] {
            let s = try! #require(q(form))
            #expect(hit(s, Row(merchant: "Tesco", amount: 12, date: day(2025, 12, 24))))
            #expect(!hit(s, Row(merchant: "Tesco", amount: 12, date: day(2025, 11, 24))))
        }
    }

    @Test("月界是半开区间:8 月最后一秒中,9 月 1 日零点不中")
    func monthBoundaryIsHalfOpen() {
        let s = try! #require(q("august"))
        #expect(hit(s, Row(merchant: "Tesco", amount: 12, date: day(2026, 8, 31, 23))))
        #expect(!hit(s, Row(merchant: "Tesco", amount: 12, date: day(2026, 9, 1, 0))))
    }

    @Test("「2026」歧义:2026 年的行中、金额 2026.xx 的行也中(年 OR 金额,不猜)")
    func yearIsAlsoAnAmount() {
        let s = try! #require(q("2026"))
        #expect(hit(s, Row(merchant: "Tesco", amount: 12, currency: "EUR",
                           date: day(2026, 3, 1))))                       // 年份解释
        #expect(hit(s, Row(merchant: "Tesco", amount: 2026.40, currency: "EUR",
                           date: day(2021, 3, 1))))                       // 金额解释
        #expect(!hit(s, Row(merchant: "Tesco", amount: 12, currency: "EUR",
                            date: day(2021, 3, 1))))
    }

    @Test("年份只认 2000~2099:「1999」「2100」不是年份(仍是金额)")
    func yearRangeIsBounded() {
        let s1999 = try! #require(q("1999"))
        #expect(!hit(s1999, Row(merchant: "Tesco", amount: 12, currency: "EUR",
                                date: day(2026, 1, 1))))
        #expect(hit(s1999, Row(merchant: "Tesco", amount: 1999.50, currency: "EUR",
                               date: day(2026, 1, 1))))
        let s2100 = try! #require(q("2100"))
        #expect(!hit(s2100, Row(merchant: "Tesco", amount: 12, currency: "EUR",
                                date: day(2026, 1, 1))))
    }

    @Test("裸数字不是月份:「8」只当金额/文字,不会把整个八月捞出来(单 token 零回归的关键)")
    func bareDigitIsNeverAMonth() {
        let s = try! #require(q("8"))
        #expect(!hit(s, Row(merchant: "Tesco", amount: 55, currency: "EUR",
                            date: day(2026, 8, 3))))
        #expect(hit(s, Row(merchant: "Tesco", amount: 8.40, currency: "EUR",
                           date: day(2026, 3, 3))))
    }

    @Test("「13月」「0月」「月」都不是月份,退回纯文字 token")
    func invalidMonthFormsAreTextOnly() {
        for form in ["13月", "0月", "月", "十三月"] {
            let s = try! #require(q(form))
            #expect(s.tokens.count == 1)
            #expect(s.tokens[0].month == nil, "\(form) 不该被当成月份")
            #expect(s.tokens[0].isTextOnly, "\(form) 应退回纯文字 token")
        }
    }

    @Test("全角数字:「２０２６」当年份、「８月」当八月(折叠只服务月/年识别)")
    func fullWidthDigits() {
        let year = try! #require(q("２０２６"))
        #expect(year.tokens[0].year == 2026)
        let month = try! #require(q("８月"))
        #expect(month.tokens[0].month == 8)
        // ⚠️ 全角数字**不**参与金额解释:那会改动单 token 的既有行为。
        #expect(year.tokens[0].amount == nil)
    }

    // MARK: - 3. 文字

    @Test("纯文字多词 = AND:「amazon uk」中「Amazon UK」,不中「Amazon DE」")
    func plainTextTokensAreAnded() {
        let s = try! #require(q("amazon uk"))
        #expect(hit(s, Row(merchant: "Amazon UK", amount: 12, date: day(2026, 8, 1))))
        #expect(!hit(s, Row(merchant: "Amazon DE", amount: 12, date: day(2026, 8, 1))))
    }

    @Test("AND 跨字段:「amazon groceries」商户中一个、分类中另一个也算命中")
    func andSpansMerchantAndCategory() {
        let s = try! #require(q("amazon groceries"))
        #expect(hit(s, Row(merchant: "Amazon UK", category: "Groceries",
                           amount: 12, date: day(2026, 8, 1))))
        #expect(!hit(s, Row(merchant: "Tesco", category: "Groceries",
                            amount: 12, date: day(2026, 8, 1))))
    }

    @Test("变音符与大小写:「cafe」中「Café Nero」(localizedStandardContains 的既有口径)")
    func diacriticInsensitiveText() {
        let s = try! #require(q("cafe"))
        #expect(hit(s, Row(merchant: "Café Nero", amount: 3.20, date: day(2026, 8, 1))))
        let compound = try! #require(q("cafe 3.2"))
        #expect(hit(compound, Row(merchant: "Café Nero", amount: 3.20, currency: "EUR",
                                  date: day(2026, 8, 1))))
    }

    @Test("多空格/前后空白被吃掉:「  18   amazon 」与「18 amazon」同解")
    func extraWhitespaceIsIgnored() {
        let messy = try! #require(q("  18   amazon "))
        #expect(messy.textTokens == ["18", "amazon"])
        let row = Row(merchant: "Amazon UK", amount: 16.06, date: day(2026, 8, 3))
        #expect(hit(messy, row) == hit(try! #require(q("18 amazon")), row))
    }

    @Test("空串与纯空白解析成 nil = 这次不算在搜索")
    func emptyInputParsesToNil() {
        #expect(q("") == nil)
        #expect(q("   ") == nil)
        #expect(q("\t ") == nil)
    }

    @Test("token 数封顶 12,多出来的丢掉(只会让结果更宽,不会漏)")
    func tokenCountIsCapped() {
        let many = (1...20).map { "w\($0)" }.joined(separator: " ")
        let s = try! #require(q(many))
        #expect(s.tokens.count == SearchQuery.maxTokens)
        #expect(s.textTokens.first == "w1")
    }

    // MARK: - 4. 单 token 与 AmountSearch 逐一 parity(零回归)

    @Test("单 token 金额:与 AmountSearch.matches 在 AmountSearchTests 的全部样本上逐一相同")
    func singleAmountTokenMatchesAmountSearchExactly() {
        // (查询, 存储金额, 币种) —— 覆盖 AmountSearchTests 的九条断言样本。
        let samples: [(String, Double, String)] = [
            ("18", 16.06, "GBP"), ("18", -16.06, "GBP"),
            ("18.78", 16.06, "GBP"), ("18.79", 16.06, "GBP"),
            ("16.06", 16.06, "GBP"), ("16", 16.06, "GBP"),
            ("18", 18.78, "EUR"), ("16", 18.78, "EUR"),
            ("17.98", 15.375, "GBP"),
            ("12", 12.99, "EUR"), ("12", 13.00, "EUR"),
            ("12.5", 12.50, "EUR"), ("12.5", 12.60, "EUR"),
            ("0", 0.40, "EUR"),
        ]
        for (raw, amount, currency) in samples {
            let core = try! #require(AmountSearch(normalizedQuery: raw, home: "EUR",
                                                  candidateCurrencies: ["GBP", "EUR"],
                                                  table: table))
            let query = try! #require(q(raw))
            // 商户/分类/备注刻意都不含查询串,把文字那三路排除掉,只比金额判定。
            let viaQuery = query.matches(merchant: "Ryanair", category: "Travel",
                                         amount: amount, currency: currency,
                                         date: day(2026, 8, 3), note: nil)
            #expect(viaQuery == core.matches(storedAmount: amount, currency: currency),
                    "「\(raw)」对 \(amount) \(currency) 的判定与 AmountSearch 不一致")
        }
    }

    @Test("单 token 金额的谓词区间就是 AmountSearch 的 fetch 区间(谓词侧零回归)")
    func singleAmountTokenBandMatchesAmountSearchFetchBand() {
        for raw in ["18", "18.78", "0", "12.5"] {
            let core = try! #require(AmountSearch(normalizedQuery: raw, home: "EUR",
                                                  candidateCurrencies: ["GBP", "EUR"],
                                                  table: table))
            let query = try! #require(q(raw))
            let band = try! #require(query.predicateHints.anchorBand)
            #expect(band.lo == core.fetchLo)
            #expect(band.hi == core.fetchHi)
        }
    }

    @Test("单 token 非金额:与现状一样只走文字,谓词里只有那一个文字锚")
    func singleTextTokenHasNoAmountInterpretation() {
        let s = try! #require(q("Tesco"))
        #expect(s.tokens.count == 1)
        #expect(s.tokens[0].amount == nil)
        #expect(s.tokens[0].isTextOnly)
        #expect(s.predicateHints.anchorText == "Tesco")
        #expect(s.predicateHints.anchorBand == nil)
        #expect(s.predicateHints.anchorDateBand == nil)
        #expect(hit(s, Row(merchant: "TESCO STORES 3421", amount: 9.99, date: day(2026, 8, 1))))
    }

    @Test("单 token 逗号折点号:「16,06」= 「16.06」,文字侧仍用原文「16,06」")
    func commaIsFoldedPerToken() {
        let s = try! #require(q("16,06"))
        #expect(s.tokens[0].raw == "16,06")
        #expect(hit(s, Row(merchant: "Tesco", amount: 16.06, date: day(2026, 8, 1))))
        // 原文命中:商户里真写着「16,06」也该中(与现状同一条 contains)。
        #expect(hit(s, Row(merchant: "Ticket 16,06", amount: 99, date: day(2026, 8, 1))))
    }

    @Test("「16,06 dining」:只中 Dining 那笔,同价的别的分类不中")
    func commaAmountPlusCategory() {
        let s = try! #require(q("16,06 dining"))
        #expect(hit(s, Row(merchant: "Nando's", category: "Dining",
                           amount: 16.06, date: day(2026, 8, 1))))
        #expect(!hit(s, Row(merchant: "Tesco", category: "Groceries",
                            amount: 16.06, date: day(2026, 8, 1))))
        #expect(!hit(s, Row(merchant: "Nando's", category: "Dining",
                            amount: 55.00, date: day(2026, 8, 1))))
    }

    @Test("退款按绝对值:「18 amazon」同样命中 -16.06 的那笔退款")
    func refundsMatchByAbsoluteValue() {
        let s = try! #require(q("18 amazon"))
        #expect(hit(s, Row(merchant: "Amazon UK", amount: -16.06, date: day(2026, 8, 3))))
    }

    @Test("表缺席 = 只匹配原币:「18 amazon」不再命中 16.06 GBP 那笔")
    func withoutRateTableOnlyOriginalAmountMatches() {
        let s = try! #require(SearchQuery.parse(raw: "18 amazon", home: "EUR",
                                                candidateCurrencies: ["GBP"], table: nil,
                                                calendar: Self.cal))
        #expect(!hit(s, Row(merchant: "Amazon UK", amount: 16.06, date: day(2026, 8, 3))))
        #expect(hit(s, Row(merchant: "Amazon UK", amount: 18.50, date: day(2026, 8, 3))))
    }

    @Test("候选币种窗口外的币种不参与折算(AmountSearch 的既有边界,组合下不变)")
    func currencyOutsideCandidateWindow() {
        let s = try! #require(q("18 amazon", table: table, candidates: ["EUR"]))
        #expect(!hit(s, Row(merchant: "Amazon UK", amount: 16.06, date: day(2026, 8, 3))))
    }

    // MARK: - 5. 谓词侧:锚、退化路径

    @Test("锚按选择性挑:纯文字 > 金额 > 年份 > 月份")
    func anchorPicksTheMostSelectiveToken() {
        #expect(try! #require(q("18 amazon")).predicateHints.anchorText == "amazon")
        #expect(try! #require(q("200 august")).predicateHints.anchorText == "200")
        #expect(try! #require(q("aug 2025")).predicateHints.anchorText == "2025")
        #expect(try! #require(q("8月 tesco")).predicateHints.anchorText == "tesco")
        #expect(try! #require(q("18 2025")).predicateHints.anchorText == "18")
        // 同档取长的:两个纯文字 token,长的当锚。
        #expect(try! #require(q("uk amazon")).predicateHints.anchorText == "amazon")
    }

    @Test("锚不是金额 token 时谓词里没有金额段(不然「18 amazon」的网会白白撑大)")
    func nonAmountAnchorCarriesNoBand() {
        let s = try! #require(q("18 amazon"))
        #expect(s.predicateHints.anchorBand == nil)
        #expect(s.predicateHints.anchorDateBand == nil)
        #expect(s.predicateHints.isNetExpressible)
    }

    @Test("年份锚带一段整年区间 —— 类型检查器只给得起这一段(见文件头实测)")
    func yearAnchorCarriesItsYearBand() {
        let s = try! #require(q("aug 2025"))
        let band = try! #require(s.predicateHints.anchorDateBand)
        #expect(band.lo == day(2025, 1, 1, 0))
        #expect(band.hi == day(2026, 1, 1, 0))
        #expect(s.predicateHints.isNetExpressible)
        // 金额解释同时保留(「2025」也可能是钱)。
        #expect(s.predicateHints.anchorBand != nil)
    }

    @Test("整句话全是月份名 → 谓词表达不了,退化成全捞(⛔ 不能只用文字段,那会漏行)")
    func monthOnlyQueryDegradesToFullScan() {
        for raw in ["august", "八月", "8月", "aug dec"] {
            let s = try! #require(q(raw))
            #expect(!s.predicateHints.isNetExpressible, "\(raw) 应退化成全捞")
        }
        // 只要还有一个别的 token,就锚在那个 token 上,网照样紧。
        #expect(try! #require(q("8月 tesco")).predicateHints.isNetExpressible)
        #expect(try! #require(q("200 august")).predicateHints.isNetExpressible)
        #expect(try! #require(q("aug 2025")).predicateHints.isNetExpressible)
    }

    // MARK: - 5.5 备注(V4)

    @Test("备注是文字 token 的第三条解释:「报销」中备注里写着它的那笔")
    func noteIsMatchedByTextTokens() {
        let s = try! #require(q("报销"))
        #expect(hit(s, Row(merchant: "Pret", amount: 12.50, date: day(2026, 8, 3),
                           note: "出差报销")))
        // 商户/分类/备注三处都没有 → 不中。
        #expect(!hit(s, Row(merchant: "Pret", amount: 12.50, date: day(2026, 8, 3))))
        #expect(!hit(s, Row(merchant: "Pret", amount: 12.50, date: day(2026, 8, 3),
                            note: "请客")))
    }

    @Test("备注参与 AND 与跨字段:「报销 pret」商户中一个、备注中另一个也算命中")
    func noteParticipatesInAnd() {
        let s = try! #require(q("报销 pret"))
        #expect(hit(s, Row(merchant: "Pret", amount: 12.50, date: day(2026, 8, 3),
                           note: "出差报销")))
        #expect(!hit(s, Row(merchant: "Costa", amount: 12.50, date: day(2026, 8, 3),
                            note: "出差报销")))
        #expect(!hit(s, Row(merchant: "Pret", amount: 12.50, date: day(2026, 8, 3),
                            note: "请客")))
    }

    @Test("备注与商户/分类同一套口径:大小写与变音符不敏感(localizedStandardContains)")
    func noteUsesTheSameTextComparison() {
        #expect(hit(try! #require(q("anna")),
                    Row(merchant: "Pret", amount: 3, date: day(2026, 8, 3), note: "Anna 请的")))
        #expect(hit(try! #require(q("cafe")),
                    Row(merchant: "Pret", amount: 3, date: day(2026, 8, 3), note: "Café 那次")))
    }

    @Test("⛔ 没有备注的行不许被备注这一维捞上屏:nil 不是「空串命中一切」")
    func nilNoteNeverMatches() {
        // `localizedStandardContains("")` 本身是 false,但这里钉的是**nil 那一支**:
        // 生产谓词里 note 只表达成 `!= nil`(超集),精确收口全靠 `matches`——
        // 这一条就是那道收口的读者。它变红意味着「所有带备注的行」会被原样倒上屏幕。
        let s = try! #require(q("报销"))
        #expect(!hit(s, Row(merchant: "Pret", amount: 12.50, date: day(2026, 8, 3), note: nil)))
        // 而「有备注、但备注里没有那个词」同样不许中 —— 这是 `isExact` 快路径被删掉的理由。
        #expect(!hit(s, Row(merchant: "Pret", amount: 12.50, date: day(2026, 8, 3),
                            note: "AA 给小李")))
    }

    // MARK: - 6. 不变式:谓词网永远是结果集的超集

    @Test("不变式:凡 matches 为真的行,必落在谓词网内(这套两层结构唯一的静默失败模式)")
    func predicateNetIsAlwaysASuperset() {
        let queries = ["18", "18 amazon", "amazon 18", "200 august", "aug 2025",
                       "八月", "8月 tesco", "2026", "16,06 dining", "amazon uk",
                       "cafe 3.2", "december", "2025 august", "18 2025",
                       "amazon uk kindle books", "Tesco",
                       // 备注这一维(V4):纯备注词、备注 + 商户、备注 + 金额三种形状。
                       "报销", "报销 tesco", "18 报销", "anna"]
        let merchants = ["Amazon UK", "Tesco", "Café Nero", "Kindle Books UK", "Ryanair"]
        let categories = ["Shopping", "Dining", "Travel"]
        let amounts: [Double] = [16.06, -16.06, 200, 2025.40, 3.20, 55]
        let currencies = ["GBP", "EUR"]
        let dates = [day(2015, 8, 9), day(2025, 8, 5), day(2025, 12, 24),
                     day(2026, 8, 3), day(2027, 8, 4), day(2031, 1, 1)]
        // ⚠️ 备注必须**同时**有 nil 与非 nil 两档:这套两层结构在备注这一维上唯一的
        // 静默失败模式是「谓词只捞得到有备注的行,而某个靠备注命中的行恰好 note == nil」——
        // 那在逻辑上不可能,但反过来「note != nil 却漏在网外」是可能的写错方式。
        let notes: [String?] = [nil, "出差报销", "Anna 请的", "AA 给小李"]

        var checked = 0
        for raw in queries {
            let s = try! #require(q(raw))
            for merchant in merchants {
                for category in categories {
                    for amount in amounts {
                        for currency in currencies {
                            for date in dates {
                                for note in notes {
                                    let row = Row(merchant: merchant, category: category,
                                                  amount: amount, currency: currency,
                                                  date: date, note: note)
                                    checked += 1
                                    if hit(s, row) {
                                        #expect(predicateNetContains(s, row),
                                                "「\(raw)」命中 \(merchant)/\(category)/\(amount)\(currency)/\(date)/\(note ?? "-") 却不在谓词网里")
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        #expect(checked == queries.count * merchants.count * categories.count
                * amounts.count * currencies.count * dates.count * notes.count)
    }

    @Test("不变式:结果永远是「整串当一个子串」的超集(改动对结果集单调,只增不减)")
    func compoundResultsAreASupersetOfTodaysPhraseMatch() {
        // 单 token 的现状 = 整串子串,多 token 的现状同样是整串子串(找不到就是空结果)。
        let phrases = ["amazon", "Tesco", "16,06", "dining",
                       "amazon uk", "18 amazon", "16,06 dining", "aug 2025"]
        let rows = [Row(merchant: "Amazon UK", amount: 16.06, date: day(2026, 8, 3)),
                    Row(merchant: "Nando's", category: "Dining", amount: 16.06,
                        date: day(2025, 8, 5)),
                    Row(merchant: "Ticket 16,06", amount: 99, date: day(2025, 8, 5)),
                    Row(merchant: "Tesco", amount: 12, date: day(2025, 8, 5))]
        for phrase in phrases {
            let s = try! #require(q(phrase))
            for row in rows {
                // 现状:整串一个子串(谓词与内存两侧都是这一条)。
                let today = row.merchant.localizedStandardContains(phrase)
                    || row.category.localizedStandardContains(phrase)
                if today {
                    #expect(hit(s, row), "「\(phrase)」在现状下命中的行,组合搜索必须照样命中")
                }
            }
        }
    }
}
