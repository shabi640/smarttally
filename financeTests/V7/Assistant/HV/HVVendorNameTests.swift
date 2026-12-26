//
//  HVVendorNameTests.swift
//  financeTests · v7 hide-vendor-names（2026-11-18 所有者定，总控转述）：同意卡、订阅页、设置小字不点名，说「掌柜 AI」；关于页、帮助照旧点名
//
//  钉住：
//  · 同意卡上所有的字（中英）、订阅页那一段（整句和三截加粗）、设置里「掌柜联网」那一行的四种小字，都不含 Anthropic / Claude / Cloudflare（不分大小写）；
//  · 同意卡标题下那一行（`said`）说「第三方服务」/ third-party；
//  · 关于页联网那一句、帮助 `keeper.cloud_consent` 第 1 段，照旧点名 Anthropic 和 Claude，并说清「掌柜 AI」/ Keeper AI；
//  · 「会发出去」第 5 小行（刷卡定店）：卡上一字不差，帮助里有一段中英都说同一件事（帮助那句的标点和卡上不同：卡上是冒号，帮助里是逗号）；
//  · 云端静态规则第一段多一句「被问到是什么模型 / 哪家公司做的，不点名」，编号规则仍是十条。
//  ⛔ 不连网、不问真的模型；只读 App 里的字与随包的帮助、规则。
//

import Testing
import Foundation
@testable import finance

@Suite(.v7Serial) @MainActor
struct HVVendorNameTests {

    /// 卡上、订阅页、设置小字上都不许出现的名字（比的时候不分大小写）。
    private static let banned = ["anthropic", "claude", "cloudflare"]

    private func expectNoVendorName(_ place: String, _ text: String) {
        let lower = text.lowercased()
        for word in Self.banned {
            let found = lower.contains(word)
            #expect(found == false, "\(place) 里有「\(word)」：\(text)")
        }
    }

    /// 同意卡上所有的字，连同各自的出处名（报错时看得出是哪一处）。
    private func consentCardStrings(_ lang: String) -> [(place: String, text: String)] {
        typealias C = AssistantConsentCopy
        var out: [(place: String, text: String)] = []
        out.append(("tag", C.tag(lang)))
        for ready in [true, false] {
            out.append(("title(onDeviceReady: \(ready))", C.title(onDeviceReady: ready, lang)))
            let decline = C.declineMeans(onDeviceReady: ready, lang)
            out.append(("declineMeans(onDeviceReady: \(ready)).label", decline.label))
            out.append(("declineMeans(onDeviceReady: \(ready)).value", decline.value))
        }
        out.append(("said", C.said(lang)))
        for (i, line) in C.sentLines(lang).enumerated() {
            out.append(("sentLines[\(i)]", line))
        }
        let sent = C.sent(lang)
        out.append(("sent.label", sent.label))
        out.append(("sent.value", sent.value))
        let notSent = C.notSent(lang)
        out.append(("notSent.label", notSent.label))
        out.append(("notSent.value", notSent.value))
        let sentTo = C.sentTo(lang)
        out.append(("sentTo.label", sentTo.label))
        out.append(("sentTo.value", sentTo.value))
        let keptFor = C.keptFor(lang)
        out.append(("keptFor.label", keptFor.label))
        out.append(("keptFor.value", keptFor.value))
        let canBeWrong = C.canBeWrong(lang)
        out.append(("canBeWrong.label", canBeWrong.label))
        out.append(("canBeWrong.value", canBeWrong.value))
        let privacy = C.privacyPolicy(lang)
        out.append(("privacyPolicy.label", privacy.label))
        out.append(("privacyPolicy.lead", privacy.lead))
        out.append(("privacyPolicy.link", privacy.link))
        out.append(("accept", C.accept(lang)))
        out.append(("decline", C.decline(lang)))
        out.append(("needsCloud", C.needsCloud(lang)))
        out.append(("turnOn", C.turnOn(lang)))
        out.append(("offline", C.offline(lang)))
        out.append(("retry", C.retry(lang)))
        return out
    }

    // MARK: - 不点名

    @Test(arguments: ["zh-Hans", "en"])
    func theConsentCardNamesNoVendor(_ lang: String) {
        let strings = consentCardStrings(lang)
        #expect(strings.isEmpty == false)
        for item in strings {
            expectNoVendorName("同意卡 \(lang) · \(item.place)", item.text)
        }
    }

    @Test(arguments: ["zh-Hans", "en"])
    func theSubscriptionPageSentenceNamesNoVendor(_ lang: String) {
        let fact = PaywallCopy.fact(lang)
        expectNoVendorName("订阅页那一段 \(lang) · 整句", fact.text)
        #expect(fact.bold.count == 3)
        for (i, bold) in fact.bold.enumerated() {
            expectNoVendorName("订阅页那一段 \(lang) · 加粗第 \(i + 1) 截", bold)
        }
    }

    /// 设置里「掌柜联网」那一行的小字：四种状态都不点名；价钱照现成的快照（取到了 / 没取到各一份）。
    @Test(arguments: ["zh-Hans", "en"])
    func theSettingsSmallPrintNamesNoVendor(_ lang: String) {
        let snapshots: [(String, SubscriptionSnapshot)] = [("never", SubscriptionFixture.never.snapshot),
                                                           ("offline", SubscriptionFixture.offline.snapshot)]
        let states: [(String, SubscriptionConsentCopy.State)] = [("online", .online), ("switchedOff", .switchedOff),
                                                                 ("notAsked", .notAsked), ("needsSubscription", .needsSubscription)]
        for (snapshotName, snapshot) in snapshots {
            for (stateName, state) in states {
                let text = SubscriptionConsentCopy.small(state, snapshot: snapshot, lang: lang)
                #expect(text.isEmpty == false)
                expectNoVendorName("设置小字 \(lang) · \(stateName) · \(snapshotName)", text)
            }
        }
    }

    // MARK: - 说「第三方服务」

    @Test func theLineUnderTheCardTitleSaysThirdParty() {
        let zh = AssistantConsentCopy.said("zh-Hans")
        let en = AssistantConsentCopy.said("en")
        #expect(zh.contains("第三方"))
        #expect(en.contains("third-party"))
        #expect(zh.contains("掌柜 AI"))
        #expect(en.contains("Keeper AI"))
    }

    // MARK: - 关于页、帮助照旧点名

    @Test(arguments: ["zh-Hans", "en"])
    func theAboutPageStillNamesAnthropicAndClaude(_ lang: String) {
        let text = AboutPrivacyCopy.keeperLine(lang: lang).text
        #expect(text.contains("Anthropic"))
        #expect(text.contains("Claude"))
        #expect(text.contains(lang == "en" ? "Keeper AI" : "掌柜 AI"))
    }

    @Test(arguments: ["zh-Hans", "en"])
    func theHelpFirstParagraphStillNamesAnthropicAndClaude(_ lang: String) throws {
        let section = try #require(AssistantHelpIndex.bundled.section("keeper.cloud_consent"))
        let first = try #require(section.paras.first)
        let text = lang == "en" ? first.body.en : first.body.zh
        #expect(text.contains("Anthropic"))
        #expect(text.contains("Claude"))
        #expect(text.contains(lang == "en" ? "Keeper AI" : "掌柜 AI"))
    }

    // MARK: - 「会发出去」第 5 小行（刷卡定店）

    @Test func theFifthSentLineIsTheCardPaymentLine() {
        let zhLine = "刷卡记的账：没有规则的商家名和你的店名，给掌柜 AI 定店"
        let enLine = "Card payments with no rule: merchant name and your shop names, for Keeper AI to pick a shop"
        let zh = AssistantConsentCopy.sentLines("zh-Hans")
        let en = AssistantConsentCopy.sentLines("en")
        #expect(zh.count == 5)
        #expect(en.count == 5)
        #expect(zh.count > 4 && en.count > 4)
        guard zh.count > 4, en.count > 4 else { return }
        #expect(zh[4] == zhLine)
        #expect(en[4] == enLine)
    }

    @Test func theHelpSaysTheCardPaymentLineToo() throws {
        let section = try #require(AssistantHelpIndex.bundled.section("keeper.cloud_consent"))
        // 帮助里这句在「会发出去的还有：…；截图记账，…」那一串里（2026-12-10 方案 §5.4 的字），冒号换成了逗号；说的还是卡上那一件事。
        let zhSentence = "刷卡记的账，没有规则的商家名和你的店名，给掌柜 AI 定店"
        let enSentence = "card payments with no rule, merchant name and your shop names, for Keeper AI to pick a shop"
        let hit = section.paras.contains { $0.body.zh.contains(zhSentence) && $0.body.en.contains(enSentence) }
        #expect(hit, "帮助 keeper.cloud_consent 里没有一段同时有中文和英文的「刷卡定店」那一句")
    }

    // MARK: - 云端静态规则

    @Test func theRulesTellTheKeeperNotToNameItsModel() throws {
        let rules = try #require(AssistantPrompt.rules)
        let sentence = "If the user asks what model you are or which company made you, do not name a model or a company and never claim to be a different one: say you are Smart Tally's Keeper, an AI, and that the help and the privacy policy say which AI service it uses. Questions about where the user's words go are answered from help as usual."
        #expect(rules.contains(sentence))
        // 加在第一段（不编号的那一段）末尾：整段以那句收尾，下一行才是第 1 条。
        let firstParagraph = String(rules.split(separator: "\n", omittingEmptySubsequences: true).first ?? "")
        #expect(firstParagraph.hasSuffix(sentence))
        // 编号规则仍是十条（数法照 `AIF4PromptTests.rulesAreTenAtMostAndCarryNothingThatChanges`）。
        let numbered = rules.split(separator: "\n").filter { line in
            guard let dot = line.firstIndex(of: ".") else { return false }
            return line[..<dot].allSatisfy(\.isNumber) && line.first?.isNumber == true
        }
        #expect(numbered.count == 10)
    }
}
