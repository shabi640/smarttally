import Testing
@testable import finance

struct LedgerKindNegationTests {
    @Test("同小句的否定档位不生效，继续读取明确的正面档位")
    func negationIsLocalToTheMention() {
        #expect(LedgerSentenceRules.kind(for: "不是借出") == nil)
        #expect(LedgerSentenceRules.kind(for: "不是垫付，是借出") == .loan)
        #expect(LedgerSentenceRules.kind(for: "不是借出，是垫付") == .reimbursable)
        #expect(LedgerSentenceRules.kind(for: "不是充值，是存入") == .savingsDeposit)
        #expect(LedgerSentenceRules.kind(for: "这是借出，不是餐饮") == .loan)
        #expect(LedgerSentenceRules.kind(for: "我充值了，那张卡不是我的") == .topUp)
    }

    @Test("六语整词否定，不命中其他词中的字母")
    func sixLanguageNegativeTopUps() {
        for text in ["不是充值", "not a top up", "pas une recharge", "keine aufladung",
                     "no recarga", "não carregamento"] {
            #expect(LedgerSentenceRules.kind(for: text) == nil, "\(text)")
        }
        #expect(LedgerSentenceRules.kind(for: "another top up") == .topUp)
        #expect(LedgerSentenceRules.kind(for: "laptop upgrade") == nil)
    }
}
