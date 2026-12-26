import Testing
@testable import finance

struct AssistantLaunchDecisionTests {
    @Test("报税/固定支出问句先走查询拒绝，不起草普通记账或新周期账")
    func unsupportedQuestionsCannotProduceAnAnswerOrCreateCard() {
        let cases: [(String, LedgerQueryRefusal)] = [
            ("今年报税要用的有几笔", .taxDimension),
            ("how much on tax-deductible stuff this year", .taxDimension),
            ("combien de dépenses déductibles fiscalement cette année", .taxDimension),
            ("wie viel für steuerlich absetzbare Ausgaben dieses Jahr", .taxDimension),
            ("cuánto gasté en compras deducibles de impuestos este año", .taxDimension),
            ("quanto gastei em despesas dedutíveis fiscalmente este ano", .taxDimension),
            ("我一年固定支出多少", .fixedCosts),
            ("what are my fixed costs per year", .fixedCosts),
            ("combien de dépenses fixes par an", .fixedCosts),
            ("wie hoch sind meine Fixkosten pro Jahr", .fixedCosts),
            ("cuánto gasto en gastos fijos al año", .fixedCosts),
            ("quanto gasto em despesas fixas por ano", .fixedCosts)
        ]
        for (text, refusal) in cases {
            #expect(AssistantRouterRules.prior(text)?.verb == .query, "\(text)：不能去配置或记账")
            #expect(LedgerQueryRules.refusal(for: text) == refusal, "\(text)：不能答无过滤的合计")
        }
        for text in ["how much on taxis this year", "how much at Taxco last month",
                     "set a recurring expense of 200", "固定支出记 200",
                     "Paid Tesco £60 total for my taxes"] {
            #expect(LedgerQueryRules.unavailableDimensionQuestion(text) == nil, "\(text)：不能凭相似单词拒绝")
        }
    }

    @Test("put 200 aside 是存入；金额间只允许金额和币种，不猜其他名词")
    func savingsWithAnAmountBetweenVerbAndParticle() {
        for text in ["put 200 aside", "put £200 aside", "set 200 GBP aside", "put 1,000 aside",
                     "putting 2k away", "put aside 300"] {
            #expect(LedgerSentenceRules.kind(for: text) == .savingsDeposit, "\(text)：存入档")
        }
        for text in ["do not put 200 aside", "put 200 chairs aside", "put 200 days aside", "output 200 aside"] {
            #expect(LedgerSentenceRules.kind(for: text) == nil, "\(text)：不定存入档")
        }
        #expect(LedgerSentenceRules.kind(for: "not put 200 aside; lent Anna 100") == .loan)
    }
}
