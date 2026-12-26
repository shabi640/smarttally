import Testing
@testable import finance

struct IndependentCountCopyTests {
    private func result(added: Int, skipped: Int) -> LedgerImportResult {
        var r = LedgerImportResult()
        r.transactionsAdded = added
        r.rulesAdded = added
        r.templatesAdded = added
        r.transactionsSkipped = skipped
        r.rulesSkipped = skipped
        r.templatesSkipped = skipped
        return r
    }

    @Test("导入摘要拆句后中文与英文逐字不变")
    func unchangedPrimaryLanguages() {
        let r = result(added: 2, skipped: 1)
        #expect(LedgerImportFlow.summary(r, appLanguage: "zh-Hans") ==
            "交易：新增 2、已有跳过 1\n规则：新增 2、与本机规则冲突已跳过 1\n模板：新增 2、已有跳过 1")
        #expect(LedgerImportFlow.summary(r, appLanguage: "en") ==
            "Transactions: 2 added, 1 already present\nRules: 2 added, 1 skipped (a local rule already covers those merchants)\nTemplates: 2 added, 1 already present")
    }

}
