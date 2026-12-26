//
//  W7ConsentLineTests.swift
//  financeTests · v7 AI 接口批 · 第四轮 W7：同意卡「会发出去」那一行按类别写全（RULINGS H3-85，改了 F10-77）
//
//  中文是用户定的原字；英文照同样的类别、同样的先后。帮助「掌柜的话会发到哪里」（`keeper.cloud_consent`）跟卡逐类一致；
//  「不会发」那一行、卡上别的字一个不动。
//  2026-11-18 所有者定（总控转述）：同意卡、订阅页、设置小字不点名，说「掌柜 AI」；关于页、帮助照旧点名 —— 设置小字改写「掌柜 AI」，
//  关于页联网那一截在「掌柜 AI」后面加「用的是美国 Anthropic 公司的 Claude」；「会发出去」第 5 小行（刷卡定店）是同一天所有者点过头的字，所以最后两小行是「订阅」「刷卡记的账」。
//

import Testing
import Foundation
@testable import finance

@Suite(.v7Serial) @MainActor
struct W7ConsentLineTests {

    /// 卡上按先后列的类别：中文、英文一一对应（第四轮 W7b：英文换成设计补稿的写法 —— place / card / warranty items）。
    static let categories: [(zh: String, en: String)] = [
        ("小票", "receipts"), ("商家", "merchant"), ("金额", "amount"), ("日期", "date"), ("备注", "note"),
        ("地点名", "place"), ("付款卡名", "card"), ("欠条和上面的人名", "IOUs and the names on them"),
        ("固定账单", "fixed bills"), ("进账", "income"), ("存钱目标", "savings goals"), ("保修的物品", "warranty items"),
        ("规则", "rules"), ("改动记录", "change history"), ("设置", "settings"),
    ]
    /// 帮助那一段的英文（这一批不碰帮助，照 W7 时写的）。
    static let helpCategoriesEn = ["receipts", "merchant", "amount", "date", "note", "place name", "card name", "IOUs and the names on them",
                                   "fixed bills", "income", "savings goals", "items under warranty", "rules", "change history", "settings"]

    @Test func theSentLineIsTheUsersWordsAndEnglishFollowsTheSameOrder() {
        let zh = AssistantConsentCopy.sent("zh-Hans")
        let en = AssistantConsentCopy.sent("en")
        #expect(zh.label == "会发出去")
        #expect(en.label == "Sent")
        // R7A（2026-11-17）：「会发出去」分成四小行；类别和先后一个没动（第二小行就是原来那一截），开头换成「你说的话：…」、结尾「用到的几个数」归第二小行。
        #expect(zh.value.hasPrefix("你说的话：这一句，连同这段对话前面几轮（你说的和掌柜答的）\n掌柜查到的账：小票（商家、金额、日期、备注、地点名、付款卡名）、"))
        #expect(zh.value.contains("、规则、改动记录、设置；用到的几个数\n每句带一行背景："))
        #expect(zh.value.hasSuffix("\n订阅：状态和续费日（取消了的是到期日）\n刷卡记的账：没有规则的商家名和你的店名，给掌柜 AI 定店"))
        // 英文：同样的类别、同样的先后（每一类在前一类之后出现）
        var cursor = en.value.startIndex
        for category in Self.categories {
            guard let range = en.value.range(of: category.en, range: cursor..<en.value.endIndex) else {
                Issue.record("英文那一行缺「\(category.en)」，或先后和中文不一样")
                continue
            }
            cursor = range.upperBound
        }
        #expect(en.value.hasPrefix("What you say: this message and this chat's earlier turns\nWhat the Keeper looks up: "))
        #expect(en.value.hasSuffix("\nSubscription: status and renewal or expiry date\nCard payments with no rule: merchant name and your shop names, for Keeper AI to pick a shop"))
        #expect(en.value == ST.straightQuotes(en.value))
        // 「不会发」那一行不动
        #expect(AssistantConsentCopy.notSent("zh-Hans").value == "整本账 · 备份 · 小票照片")
        #expect(AssistantConsentCopy.notSent("en").value == "the whole ledger · backups · photos")
    }

    /// 关于页、设置「掌柜联网」开着时的小字：同一件事的简写跟着改成「查到的账」/ records（总控照 H3-85 推的同类，待用户过目）；
    /// 关于页没联网那半句不动。
    @Test func theTwoSummariesSayRecordsNotJustReceipts() {
        let aboutZh = AboutPrivacyCopy.keeperLine(lang: "zh-Hans").text
        #expect(aboutZh.contains("掌柜联网了：你说的话和它查到的账发给掌柜 AI 去读，掌柜 AI 用的是美国 Anthropic 公司的 Claude；整本账、备份、小票照片不发。"))
        #expect(aboutZh.contains("掌柜没联网：用手机自带的，不上传任何一张小票。"))
        let aboutEn = AboutPrivacyCopy.keeperLine(lang: "en").text
        #expect(aboutEn.contains("Keeper online: what you say and the records it looks up go to Keeper AI, which runs on Claude by Anthropic in the US; the full ledger, backups and receipt photos never do."))
        #expect(aboutEn.contains("Keeper offline: it uses the phone's built-in model and uploads no receipt."))
        let never = SubscriptionFixture.never.snapshot
        #expect(SubscriptionConsentCopy.small(.online, snapshot: never, lang: "zh-Hans") == "开着 · 你说的话和查到的账发给掌柜 AI · 随时能关")
        #expect(SubscriptionConsentCopy.small(.online, snapshot: never, lang: "en")
                == "On · what you say and the records it looks up go to Keeper AI · off any time")
    }

    /// 帮助「掌柜的话会发到哪里」逐类跟卡一致（中英）。
    @Test func theHelpListsTheSameCategories() throws {
        let section = try #require(AssistantHelpIndex.bundled.section("keeper.cloud_consent"))
        let zh = section.paras.map { $0.body.zh }.joined(separator: "\n")
        let en = section.paras.map { $0.body.en }.joined(separator: "\n")
        for category in Self.categories where !zh.contains(category.zh) { Issue.record("帮助里没有「\(category.zh)」") }
        for word in Self.helpCategoriesEn where !en.contains(word) { Issue.record("help is missing \(word)") }
        #expect(zh.contains("掌柜为了回答去查到的账"))
        #expect(en.contains("the records the Keeper looks up to answer"))
    }
}
