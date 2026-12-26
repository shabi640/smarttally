import Testing
@testable import finance

struct CompoundRequestSafetyTests {
    @Test("删除不能把背景句的时段/档位借给动作句")
    func deletionRequiresOneConsistentScope() {
        let text = "上个月的报销还没回来，把上周那些打车的账都删了"
        let request = LedgerEditRules.resolve(utterance: text, raw: [:], categories: ["打车"])
        #expect(request.hasCrossClauseScope)
        #expect(LedgerEditRules.unsupported(request) == .crossClauseScope)
        #expect(EntryEditRules.resolve(utterance: text, request: request, receiptID: nil) == nil)

        let separated = LedgerEditRules.resolve(utterance: "上周的打车账，全部删掉", raw: [:], categories: ["打车"])
        #expect(separated.hasCrossClauseScope, "单独限定句不能让动作句退到默认本月")
        let twoActions = LedgerEditRules.resolve(utterance: "delete Tesco last month; delete Starbucks this month",
                                                raw: [:], merchants: ["Tesco", "Starbucks"])
        #expect(twoActions.hasCrossClauseScope)
        for safe in ["把上周那些打车的账都删了", "天气不错，把上周那些打车的账都删了"] {
            let request = LedgerEditRules.resolve(utterance: safe, raw: [:], categories: ["打车"])
            #expect(!request.hasCrossClauseScope, "\(safe)：一致条件仍可预览")
            #expect(LedgerEditRules.unsupported(request) == nil)
        }
    }

    /// ⭐ B069（2026-10-13）：端侧 Agent 方案 gap 文档 D2 的原句（方案原文不在仓里，取自 session 140ba442 的记录）。
    /// 327e3666（U65）的同一机制覆盖它：整句 scope 带着查询子句里的「餐饮」，唯一删除子句单独看没有这个分类
    /// ⇒ 跨子句 scope 不一致 ⇒ 拒。此前只是读代码推出来的，这里钉成读者。
    @Test("D2 原句：查询子句的分类不许借给删除子句（跨子句 scope 不一致即拒）")
    func agentProposalD2SentenceIsRefused() {
        let text = "今天和老王吃饭AA转他 75，顺便帮我查查这个月餐饮超标没，哦对，把上个礼拜买键盘的那笔删了"
        let request = LedgerEditRules.resolve(utterance: text, raw: [:], categories: ["餐饮"])
        #expect(request.hasCrossClauseScope)
        #expect(LedgerEditRules.unsupported(request) == .crossClauseScope)
        #expect(EntryEditRules.resolve(utterance: text, request: request, receiptID: nil) == nil)
    }

    @Test("读路遇另一句带写动作才拒绝；两段查询不凭逗号拒绝")
    func queryDoesNotSilentlyDropAWriteAction() {
        #expect(LedgerQueryRules.refusal(for: "上个月花了多少，把上周打车账删了") == .mixedActions)
        #expect(LedgerQueryRules.refusal(for: "how much last month; delete all Tesco entries") == .mixedActions)
        #expect(LedgerQueryRules.refusal(for: "上个月花了多少，这个月花了多少") == nil)
        #expect(LedgerSentenceRules.clauses(in: "delete entries over £1,000.50; then ask me") ==
                ["delete entries over £1,000.50", "then ask me"])
    }

    @Test("Siri 只新记账，查询/修改/指代和纠错先指向 App")
    func siriCannotTurnAnEditIntoANewEntry() {
        for text in ["how much did I spend last month", "delete all my entries", "set budget to 200",
                     "把刚才那笔改成 65", "那笔是 65", "不是 55，是 65", "应该是 65",
                     "delete that Starbucks entry", "不对，是 65", "错了是 65", "wrong, it is 65"] {
            #expect(LogSentenceIntent.requiresAssistant(text), "\(text)：不能生成新支出")
        }
        for text in ["Starbucks 4.50", "昨天星巴克 32", "put 200 aside"] {
            #expect(!LogSentenceIntent.requiresAssistant(text), "\(text)：正常新记账不拦")
        }
    }
}
