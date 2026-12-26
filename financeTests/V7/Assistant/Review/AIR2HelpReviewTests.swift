//
//  AIR2HelpReviewTests.swift
//  financeTests · v7 AI 接口批 · 对抗复审 R2：帮助（help_search / help_get 的底稿 `AssistantHelp.json`）
//
//  这几条是复审时找到的缺陷，**现在会失败、修好后会通过**（docs/v7/ai/R2-FINDINGS.md 对应编号）。
//  只读随 App 打包的那一份帮助（`AssistantHelpIndex.bundled`），不碰库、不联网。
//

import Testing
import Foundation
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIR2HelpReviewTests {

    private var help: AssistantHelpIndex { AssistantHelpIndex.bundled }

    private func allText(_ id: String, _ lang: String) -> String {
        guard let s = help.section(id) else { return "" }
        return ([s.title.text(lang)] + s.paras.map { $0.body.text(lang) }).joined(separator: "\n")
    }

    /// R2-M1：帮助「掌柜的话会发到哪里」说会发「商户名单」，定稿的同意卡（`AssistantConsentCopy.sent`，总控 11-11）已经拿掉了这一项
    /// （抽取那条路实际不发商户名单）。用户读到的两处说法必须一致。
    @Test func consentHelpSaysTheSameAsTheConsentCard() throws {
        let section = try #require(help.section("keeper.cloud_consent"))
        let zh = allText(section.id, "zh-Hans")
        let en = allText(section.id, "en")
        let cardZh = AssistantConsentCopy.sent("zh-Hans").value
        let cardEn = AssistantConsentCopy.sent("en").value
        #expect(cardZh.contains("商户名单") == false)                    // 卡上没有（前提）
        #expect(zh.contains("商户名单") == false, "帮助说会发「商户名单」，同意卡上已经没有这一项")
        #expect(cardEn.contains("merchants") == false)
        #expect(en.contains("list of merchants") == false, "help says the list of merchants is sent; the consent card no longer says so")
    }

    /// R2-M2：明显与账本无关的问话，`help_search` 应该回空（规格 §5.6「找不到就回空数组，助手照实说不知道，不编」），
    /// 最多命中「掌柜管不了的事」那一节。现在「今天天气怎么样」第一名是「街区首页的『今天』那一块」，
    /// 「帮我订一张去巴黎的机票」是「欠条：收到了、还了…」，「你是谁」是「记一张欠条」。
    @Test func offTopicQuestionsFindNothing() {
        let allowed: Set<String> = ["keeper.off_topic"]
        let zh = ["今天天气怎么样", "帮我订一张去巴黎的机票", "你是谁", "比特币现在多少钱", "今天股票涨了吗"]
        for q in zh {
            let ids = help.search(q, limit: 3, lang: "zh-Hans").map(\.id)
            if !Set(ids).isSubset(of: allowed) { Issue.record("「\(q)」命中了无关的节：\(ids)") }
        }
        let en = ["what's the weather today", "bitcoin price"]
        for q in en {
            let ids = help.search(q, limit: 3, lang: "en").map(\.id)
            if !Set(ids).isSubset(of: allowed) { Issue.record("\"\(q)\" hit unrelated sections: \(ids)") }
        }
    }

    /// R2-M3：「欠条为什么有两套算法」说「掌柜」按「人 × 币种」算净额；可掌柜的 `get_bank` 只出钱庄页那一套（`basis: per_iou`），
    /// 端侧掌柜的钱庄答案（`KeeperBankAnswers`）也读 `IOUEngine` 逐张算。帮助里讲口径的话要和接口的 `basis` 一致。
    @Test func iouTwoMethodsDoesNotPutTheKeeperOnTheNettedSide() throws {
        let section = try #require(help.section("num.iou_two_methods"))
        let zh = section.paras.first?.body.zh ?? ""
        let en = section.paras.first?.body.en ?? ""
        #expect(zh.contains("和掌柜按") == false, "帮助说掌柜按人 × 币种轧净额，get_bank 是 per_iou")
        #expect(en.contains("and the Keeper net") == false, "help says the Keeper nets per person; get_bank is per_iou")
    }

    /// R2-L1：帮助是给用户读的，不能出现内部代号「v7」（`keeper.confirm`：「批量改和批量删在 v7 里都可以…」）。
    @Test func helpNeverSaysTheInternalCodeName() {
        for s in help.sections {
            for lang in ["zh-Hans", "en"] {
                let text = allText(s.id, lang)
                if text.range(of: #"\bv7\b"#, options: [.regularExpression, .caseInsensitive]) != nil {
                    Issue.record("\(s.id)（\(lang)）里有内部代号 v7")
                }
            }
        }
    }
}
