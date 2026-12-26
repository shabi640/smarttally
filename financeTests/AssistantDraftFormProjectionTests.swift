import Testing
@testable import finance

struct AssistantDraftFormProjectionTests {
    private var draft: LedgerSentenceDraft {
        var draft = LedgerSentenceDraft(merchant: "Gym", amount: 300, amountToken: "300",
                                        amountCandidateCount: 1, currency: "GBP")
        draft.kind = .topUp
        draft.accountName = "Private coaching"
        draft.sessionCount = 10
        draft.shared = true
        draft.splitNames = ["Amy", "Bo"]
        return draft
    }

    @Test("全关时卡/表单接不住的格回落，原草稿重开原样恢复")
    func allOffDoesNotDestroyTheOriginalDraft() {
        let original = draft
        var expected = original
        expected.kind = nil
        expected.accountName = nil
        expected.sessionCount = nil
        expected.shared = false
        expected.splitNames = nil
        #expect(original.formGated(modules: .none, sessionCountRowVisible: false,
                                   aaSplitOn: false) == expected)
        #expect(original == draft)
        #expect(original.formGated(modules: .all, sessionCountRowVisible: true,
                                   aaSplitOn: true) == original)
    }

    @Test("仍有去向菜单时兜底卡值可核对，储值关闭只收掉次数")
    func anotherModuleKeepsTheFormFallbackVisible() {
        let projected = draft.formGated(modules: .init(iouLedger: true),
                                        sessionCountRowVisible: false, aaSplitOn: true)
        #expect(projected.kind == .topUp)
        #expect(projected.accountName == draft.accountName)
        #expect(projected.sessionCount == nil)
        #expect(projected.shared && projected.splitNames == draft.splitNames)
    }

    @Test("普通草稿起步带次数时沿用表单 seededSessionCount 约定")
    func seededCountsCanStillBeReviewedWhenEnabled() {
        var plain = draft
        plain.kind = nil
        plain.accountName = nil
        #expect(plain.formGated(modules: .init(storedValue: true),
                                sessionCountRowVisible: true, aaSplitOn: true).sessionCount == 10)
        #expect(plain.formGated(modules: .init(storedValue: true),
                                sessionCountRowVisible: false, aaSplitOn: true).sessionCount == nil)
    }

    @Test("五模块组合与表单菜单可见性一致，投影幂等且不影响金额商户")
    func moduleCombinationsKeepTheFormContract() {
        for bits in 0..<32 {
            let flags = DestinationMenu.ModuleFlags(storedValue: bits & 1 != 0,
                savingsGoal: bits & 2 != 0, iouLedger: bits & 4 != 0,
                relationsLedger: bits & 8 != 0, expenseClaims: bits & 16 != 0)
            let projected = draft.formGated(modules: flags,
                sessionCountRowVisible: flags.storedValue, aaSplitOn: false)
            #expect((projected.kind != nil) == (bits != 0))
            #expect((projected.accountName != nil) == (bits != 0))
            #expect((projected.sessionCount != nil) == flags.storedValue)
            #expect(projected.amount == draft.amount && projected.merchant == draft.merchant)
            #expect(projected.formGated(modules: flags,
                sessionCountRowVisible: flags.storedValue, aaSplitOn: false) == projected)
        }
    }
}
