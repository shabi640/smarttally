//
//  CNConsentCopyTests.swift
//  financeTests · v7 中国内地版 · 同意卡 / 关于页上按区取的字
//
//  钉的是：① 每个带区的函数，`.us` 与不带区的老函数逐字相同（中英）—— 非内地一个字不变；② cn 的每一句逐字（领班拟的、等所有者过目的那几句；改字时这里要一起改）；
//  ③ cn 卡上所有字（中英，含标签 / 两种标题 / 两种「先不用」/ 发出去的几小行 / 不会发 / AI 会出错 / 带区的那几句）都不含供应商名
//  （anthropic / claude / cloudflare / alibaba / 阿里 / qwen / 千问 / 通义）；④ cn 的隐私政策网址 fragment 与主机路径；
//  ⑤ 关于页掌柜那句：`.us` 与改前原句逐字相同（中英各钉一次原文）、cn 带 / 不带备案那一小句、模型名；⑥ App 备案号那一行；⑦ 同意卡各行（`KeeperConsentCardText.lines`）跟卡的区走。
//  跑法：`bash scripts/v7/test.sh financeTests/CNConsentCopyTests`
//

import Testing
import Foundation
@testable import finance

@Suite(.v7Serial) @MainActor
struct CNConsentCopyTests {

    private static let langs = ["zh-Hans", "en"]
    private static let vendorWords = ["anthropic", "claude", "cloudflare", "alibaba", "阿里", "qwen", "千问", "通义"]

    private func vendorHits(_ text: String) -> [String] {
        let lower = text.lowercased()
        return Self.vendorWords.filter { lower.contains($0) }
    }

    // MARK: - ① .us 与老函数逐字相同

    @Test func theUsVersionsAreTheOriginals() {
        for lang in Self.langs {
            #expect(AssistantConsentCopy.said(.us, lang) == AssistantConsentCopy.said(lang))
            let sentTo = AssistantConsentCopy.sentTo(.us, lang), sentToOld = AssistantConsentCopy.sentTo(lang)
            #expect(sentTo.label == sentToOld.label && sentTo.value == sentToOld.value)
            let kept = AssistantConsentCopy.keptFor(.us, lang), keptOld = AssistantConsentCopy.keptFor(lang)
            #expect(kept.label == keptOld.label && kept.value == keptOld.value)
            let privacy = AssistantConsentCopy.privacyPolicy(.us, lang), privacyOld = AssistantConsentCopy.privacyPolicy(lang)
            #expect(privacy.label == privacyOld.label && privacy.lead == privacyOld.lead && privacy.link == privacyOld.link)
            #expect(AssistantConsentCopy.privacyURL(.us, lang) == AssistantConsentCopy.privacyURL(lang))
        }
    }

    @Test func theUsOriginalsAreStillTheSameWords() {
        // 老函数一字没动：钉两句头尾，免得带区的重载改着改着带偏了它们。
        #expect(AssistantConsentCopy.said("zh-Hans") == "你说的话会发到美国，给掌柜 AI（第三方服务）去读")
        #expect(AssistantConsentCopy.sentTo("en").value == "Keeper AI in the US, via a US network firm at its data centre nearest you")
        #expect(AssistantConsentCopy.privacyPolicy("zh-Hans").link == "到了美国怎么保护")
    }

    // MARK: - ② cn 逐字

    @Test func theCnSentencesAreVerbatim() {
        #expect(AssistantConsentCopy.said(.cn, "zh-Hans") == "你说的话会经过英国，发到中国内地，给掌柜 AI（第三方服务）去读")
        #expect(AssistantConsentCopy.said(.cn, "en") == "What you say goes via the UK to mainland China, for Keeper AI (a third-party service) to read")

        let sentToZh = AssistantConsentCopy.sentTo(.cn, "zh-Hans")
        #expect(sentToZh.label == "发到哪")
        #expect(sentToZh.value == "中国内地的掌柜 AI；路上先经过一家美国网络公司（在离你最近的机房转发），再经过我们在英国的服务器")
        let sentToEn = AssistantConsentCopy.sentTo(.cn, "en")
        #expect(sentToEn.label == "Sent to")
        #expect(sentToEn.value == "Keeper AI in mainland China, via a US network firm at its data centre nearest you, then our server in the UK")

        let keptZh = AssistantConsentCopy.keptFor(.cn, "zh-Hans")
        #expect(keptZh.label == "留多久")
        #expect(keptZh.value == "我们的服务器只转手，不留这些内容。掌柜 AI 那边按法律法规要求保存调用时产生的数据；不拿去训练模型。")
        let keptEn = AssistantConsentCopy.keptFor(.cn, "en")
        #expect(keptEn.label == "Kept for")
        #expect(keptEn.value == "Our server keeps none of it. Keeper AI stores data from each request as laws and regulations require; never used for training.")

        let privacyZh = AssistantConsentCopy.privacyPolicy(.cn, "zh-Hans")
        #expect(privacyZh.label == "隐私政策")
        #expect(privacyZh.lead == "同意之前请看：")
        #expect(privacyZh.link == "发到中国内地怎么保护")
        let privacyEn = AssistantConsentCopy.privacyPolicy(.cn, "en")
        #expect(privacyEn.label == "Privacy policy")
        #expect(privacyEn.lead == "Read first: ")
        #expect(privacyEn.link == "safeguards for mainland China")
    }

    @Test func theCnKeptForLineSaysNoNumberOfDays() {
        // 阿里云中国站没写留存多久，所以不写天数（出处与理由在 `AssistantConsentCopy.keptFor(_:_:)` 的注释里）。
        for lang in Self.langs {
            let value = AssistantConsentCopy.keptFor(.cn, lang).value
            if value.contains("30") || value.lowercased().contains("days") || value.contains("天") || value.lowercased().contains("year") {
                Issue.record("不该写天数 / 年限：\(lang)")
            }
        }
    }

    // MARK: - ③ cn 卡上不点名

    @Test func theCnCardNamesNoVendor() {
        var texts: [String] = []
        for lang in Self.langs {
            texts.append(AssistantConsentCopy.tag(lang))
            texts.append(AssistantConsentCopy.title(lang))
            texts.append(AssistantConsentCopy.title(onDeviceReady: true, lang))
            texts.append(AssistantConsentCopy.title(onDeviceReady: false, lang))
            texts.append(AssistantConsentCopy.said(.cn, lang))
            texts.append(AssistantConsentCopy.decline(lang))
            texts.append(AssistantConsentCopy.accept(lang))
            texts.append(AssistantConsentCopy.needsCloud(lang))
            texts.append(AssistantConsentCopy.turnOn(lang))
            texts.append(AssistantConsentCopy.offline(lang))
            texts.append(AssistantConsentCopy.retry(lang))
            texts += AssistantConsentCopy.sentLines(lang)
            var pairs: [(label: String, value: String)] = []
            pairs.append(AssistantConsentCopy.sent(lang))
            pairs.append(AssistantConsentCopy.notSent(lang))
            pairs.append(AssistantConsentCopy.sentTo(.cn, lang))
            pairs.append(AssistantConsentCopy.keptFor(.cn, lang))
            pairs.append(AssistantConsentCopy.canBeWrong(lang))
            pairs.append(AssistantConsentCopy.declineMeans(onDeviceReady: true, lang))
            pairs.append(AssistantConsentCopy.declineMeans(onDeviceReady: false, lang))
            for pair in pairs { texts += [pair.label, pair.value] }
            let privacy = AssistantConsentCopy.privacyPolicy(.cn, lang)
            texts += [privacy.label, privacy.lead, privacy.link]
            // 卡上真正排出来的各行（两种设备各一张）
            for ready in [true, false] {
                let model = KeeperConsentCardModel(onDeviceReady: ready, region: .cn)
                for row in KeeperConsentCardText.lines(model, lang: lang) { texts += [row.label] + row.lines }
                texts.append(KeeperConsentCardText.title(model, lang: lang))
            }
        }
        #expect(texts.count > 40)
        for text in texts where !vendorHits(text).isEmpty {
            Issue.record("cn 卡上不该点名：\(text)")
        }
    }

    // MARK: - ④ 网址

    @Test func theCnPrivacyURLPointsAtTheMainlandSectionOfTheSamePage() throws {
        let zh = AssistantConsentCopy.privacyURL(.cn, "zh-Hans")
        let en = AssistantConsentCopy.privacyURL(.cn, "en")
        #expect(zh.fragment == "cn-transfer-zh")
        #expect(en.fragment == "cn-transfer")
        #expect(AboutInfo.cnTransferAnchor == "cn-transfer")
        #expect(AboutInfo.cnTransferAnchorZH == "cn-transfer-zh")
        #expect(zh == AboutInfo.privacyCNTransferURL(lang: "zh-Hans"))
        let base = try #require(URLComponents(url: AboutInfo.privacyURL, resolvingAgainstBaseURL: false))
        for url in [zh, en] {
            let parts = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
            #expect(parts.scheme == base.scheme)
            #expect(parts.host == base.host)
            #expect(parts.path == base.path)
            #expect(parts.query == nil)
        }
        // 美国那条没动
        #expect(AssistantConsentCopy.privacyURL(.us, "zh-Hans").fragment == "us-transfer-zh")
        #expect(AssistantConsentCopy.privacyURL(.us, "en").fragment == "us-transfer")
    }

    // MARK: - ⑦ 同意卡各行跟卡的区走

    @Test func theCardRowsFollowTheCardsRegion() {
        for lang in Self.langs {
            let us = KeeperConsentCardText.lines(KeeperConsentCardModel(onDeviceReady: true, region: .us), lang: lang)
            let cn = KeeperConsentCardText.lines(KeeperConsentCardModel(onDeviceReady: true, region: .cn), lang: lang)
            #expect(us.map(\.label) == cn.map(\.label), "行名、行数、排法都不变")
            #expect(us.map(\.kind) == cn.map(\.kind))
            // 美国那张：这三行就是老函数的字
            #expect(us[2].value == AssistantConsentCopy.sentTo(lang).value)
            #expect(us[3].value == AssistantConsentCopy.keptFor(lang).value)
            #expect(us[5].linkParts.link == AssistantConsentCopy.privacyPolicy(lang).link)
            #expect(us[5].region == KeeperRegion.us)
            // 内地那张
            #expect(cn[2].value == AssistantConsentCopy.sentTo(.cn, lang).value)
            #expect(cn[3].value == AssistantConsentCopy.keptFor(.cn, lang).value)
            #expect(cn[5].linkParts.link == AssistantConsentCopy.privacyPolicy(.cn, lang).link)
            #expect(cn[5].region == KeeperRegion.cn)
            // 别的行（AI 会出错 / 先不用）两张一样
            for index in [4, 6] where us[index].lines != cn[index].lines {
                Issue.record("这一行不该跟区走：\(us[index].label)（\(lang)）")
            }
            // 下一版 · 截图记账：「会发出去」第 6 小行、「不会发」的「截图本身」只在美国那张卡上；内地那张卡一字不动（就是不带区的老函数那五小行 / 那一句）
            #expect(cn[0].lines == AssistantConsentCopy.sentLines(lang))
            #expect(cn[0].lines.count == 5, "内地卡没有第 6 小行")
            #expect(us[0].lines == AssistantConsentCopy.sentLines(lang) + [AssistantConsentCopy.sentScreenshotLine(lang)])
            #expect(cn[1].lines == [AssistantConsentCopy.notSent(lang).value], "内地卡的「不会发」是旧字")
            #expect(us[1].lines == [AssistantConsentCopy.notSent(.us, lang).value])
        }
    }

    @Test func aCardKeepsTheRegionItWasShownWith() {
        let card = KeeperConsentCardModel(onDeviceReady: true, heldUtterance: "咖啡 4.5", region: .cn)
        #expect(card.region == KeeperRegion.cn)
        #expect(card.heldUtterance == "咖啡 4.5")
        defer { KeeperRegionStore.clearTestOverride() }
        KeeperRegionStore.setTestOverride(storefront: "CHN", server: nil)
        #expect(KeeperConsentCardModel(onDeviceReady: true).region == KeeperRegion.cn, "不传 = 显示用的那一区")
        KeeperRegionStore.setTestOverride(storefront: "GBR", server: nil)
        #expect(KeeperConsentCardModel(onDeviceReady: true).region == KeeperRegion.us)
    }

    // MARK: - ⑤ 关于页那一句

    private static let usAboutZh = "账都在你手机里，备份你自己导；删了 App 账就没了，所以先导出。掌柜没联网：用手机自带的，不上传任何一张小票。掌柜联网了：你说的话和它查到的账发给掌柜 AI 去读，掌柜 AI 用的是美国 Anthropic 公司的 Claude；整本账、备份、小票照片不发。"
    private static let usAboutEn = "Your books stay on your phone and backups are yours to export; deleting the app deletes them, so export first. Keeper offline: it uses the phone's built-in model and uploads no receipt. Keeper online: what you say and the records it looks up go to Keeper AI, which runs on Claude by Anthropic in the US; the full ledger, backups and receipt photos never do."

    @Test func theUsAboutLineIsTheOriginalWord() {
        let zh = AboutPrivacyCopy.keeperLine(lang: "zh-Hans", region: .us)
        #expect(zh.text == Self.usAboutZh)
        #expect(zh.bold == ["掌柜没联网", "掌柜联网了"])
        let en = AboutPrivacyCopy.keeperLine(lang: "en", region: .us)
        #expect(en.text == Self.usAboutEn)
        #expect(en.bold == ["Keeper offline", "Keeper online"])
    }

    @Test func theAboutLineWithoutARegionFollowsTheCurrentRegion() {
        defer { KeeperRegionStore.clearTestOverride() }
        KeeperRegionStore.setTestOverride(storefront: "GBR", server: nil)
        #expect(AboutPrivacyCopy.keeperLine(lang: "zh-Hans").text == Self.usAboutZh)
        #expect(AboutPrivacyCopy.keeperLine(lang: "en").text == Self.usAboutEn)
        KeeperRegionStore.setTestOverride(storefront: "CHN", server: nil)
        #expect(AboutPrivacyCopy.keeperLine(lang: "zh-Hans").text == AboutPrivacyCopy.keeperLine(lang: "zh-Hans", region: .cn).text)
        #expect(AboutPrivacyCopy.keeperLine(lang: "zh-Hans").text != Self.usAboutZh)
    }

    @Test func theCnAboutLineWithoutFilingNumbers() {
        let zh = AboutPrivacyCopy.keeperLine(lang: "zh-Hans", region: .cn, filingClause: "")
        #expect(zh.text == "账都在你手机里，备份你自己导；删了 App 账就没了，所以先导出。掌柜没联网：不用 AI，不上传任何一张小票。掌柜联网了：你说的话和它查到的账经我们在英国的服务器，发到中国内地给掌柜 AI 去读，掌柜 AI 用的是阿里云的通义千问 Qwen3.8-Flash 模型；整本账、备份、小票照片不发。")
        #expect(zh.bold == ["掌柜没联网", "掌柜联网了"])
        #expect(!zh.text.contains("备案"))
        #expect(!zh.text.contains("{{"))
        let en = AboutPrivacyCopy.keeperLine(lang: "en", region: .cn, filingClause: "")
        #expect(en.text == "Your books stay on your phone and backups are yours to export; deleting the app deletes them, so export first. Keeper offline: no AI is used and no receipt is uploaded. Keeper online: what you say and the records it looks up go via our server in the UK to Keeper AI in mainland China, which runs on Alibaba Cloud's Tongyi Qianwen model Qwen3.8-Flash; the full ledger, backups and receipt photos never do.")
        #expect(en.bold == ["Keeper offline", "Keeper online"])
        #expect(!en.text.lowercased().contains("filing"))
        #expect(!en.text.contains("{{"))
    }

    @Test func theCnAboutLineCarriesTheFilingClauseWhenGiven() {
        let zhClause = CNMainlandFiling.modelClause("zh-Hans", name: "测试名", number: "测试号")
        let zh = AboutPrivacyCopy.keeperLine(lang: "zh-Hans", region: .cn, filingClause: zhClause)
        #expect(zh.text.contains("测试名"))
        #expect(zh.text.contains("测试号"))
        #expect(zh.text.contains("Qwen3.8-Flash 模型，备案名称「测试名」，备案号 测试号；整本账"))
        let enClause = CNMainlandFiling.modelClause("en", name: "test-name", number: "test-no")
        let en = AboutPrivacyCopy.keeperLine(lang: "en", region: .cn, filingClause: enClause)
        #expect(en.text.contains("Qwen3.8-Flash, registered as test-name, filing No. test-no; the full ledger"))
    }

    @Test func theCnAboutLineDefaultsToTheOwnersFilledValues() {
        // 不传 filingClause = 取 `CNMainlandFiling.modelClause(lang)`（所有者没填 = 空串 = 与传 "" 相同；填了就带上，两种情况都成立）。
        for lang in Self.langs {
            let byDefault = AboutPrivacyCopy.keeperLine(lang: lang, region: .cn)
            let explicit = AboutPrivacyCopy.keeperLine(lang: lang, region: .cn, filingClause: CNMainlandFiling.modelClause(lang))
            #expect(byDefault.text == explicit.text)
        }
    }

    // MARK: - ⑥ App 备案号那一行

    @Test func theIcpRowNeedsBothTheMainlandRegionAndANumber() {
        #expect(AboutCNFiling.icpRow(lang: "zh-Hans", region: .us, number: "测试号") == nil)
        #expect(AboutCNFiling.icpRow(lang: "zh-Hans", region: .cn, number: "") == nil)
        #expect(AboutCNFiling.icpRow(lang: "zh-Hans", region: .cn, number: "  \n") == nil)
        let zh = AboutCNFiling.icpRow(lang: "zh-Hans", region: .cn, number: "测试号")
        #expect(zh?.label == "App 备案号")
        #expect(zh?.value == "测试号")
        #expect(zh?.small == "beian.miit.gov.cn")
        let en = AboutCNFiling.icpRow(lang: "en", region: .cn, number: "test-no")
        #expect(en?.label == "App filing No.")
        #expect(en?.value == "test-no")
        #expect(en?.small == "beian.miit.gov.cn")
    }

    @Test func theIcpRowDefaultsToTheCurrentRegion() {
        defer { KeeperRegionStore.clearTestOverride() }
        KeeperRegionStore.setTestOverride(storefront: "GBR", server: nil)
        #expect(AboutCNFiling.icpRow(lang: "zh-Hans", number: "测试号") == nil)
        KeeperRegionStore.setTestOverride(storefront: "CHN", server: nil)
        #expect(AboutCNFiling.icpRow(lang: "zh-Hans", number: "测试号")?.value == "测试号")
    }
}
