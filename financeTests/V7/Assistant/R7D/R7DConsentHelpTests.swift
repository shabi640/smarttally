//
//  R7DConsentHelpTests.swift
//  financeTests · v7 R7D —— 帮助「掌柜的话会发到哪里」（`keeper.cloud_consent`）跟新同意卡对齐
//
//  UI-SPEC §3.27 第 6 件那张表（会发出去 / 不会发 / 留多久 / 隐私政策入口）。这一节是发给模型的（`help_search` / `help_get` 读它），
//  所以字改了要钉死：三段变四段 —— 第 1 段（short）和最后一段（why）原样不动，中间原来一段「会发 · 不会发」拆成两段
//  （会发出去的有 / 不会发的有 + 留多久）。每段 ≤ `AssistantHelpIndex.paraCharLimit`（600）、第 1 段 ≤ 360。
//  字是领班照同意卡新稿拼的；`AssistantHelp.json` 由 `scripts/v7/ai/build-help.py` 从 `help-src/40-keeper.txt` 生成。
//  2026-11-18 所有者定（总控转述）：同意卡、订阅页、设置小字不点名，说「掌柜 AI」；关于页、帮助照旧点名 —— 帮助第 1 段改写成「掌柜 AI（用的是美国 Anthropic 公司的 Claude 模型）」，
//  「会发出去的有」后面新起一段（刷卡记的账，同一天所有者点过头的字），所以现在是五段：short / follows ×3 / why；原来的「不会发 · 留多久」从第 3 段挪到第 4 段，why 从第 4 段挪到第 5 段。
//

import Testing
import Foundation
@testable import finance

@Suite(.v7Serial) @MainActor
struct R7DConsentHelpTests {

    /// 第 1 段（2026-11-18 起：写「掌柜 AI」并说清是美国 Anthropic 公司的 Claude）；最后一段 why 在下面（2026-12-10 换了新字）。
    private static let shortZh = "掌柜有两种用法：你同意联网，它就把你的话发给云端的掌柜 AI 去理解（掌柜 AI 用的是美国 Anthropic 公司的 Claude 模型），能办的事更多；不同意，它用手机自带的 Apple 智能，能办的少一些。第一次用掌柜时问你一次，设置里能随时关掉。"
    private static let shortEn = "The Keeper works in two ways: if you agree to go online, it sends what you say to Keeper AI in the cloud, which runs on Claude by Anthropic in the US, to understand it, and can do more; if you don't, it uses the phone's own Apple Intelligence and can do less. It asks you once the first time you use the Keeper, and you can switch it off any time in Settings."
    /// 2026-12-10：截图记账交给掌柜 AI 读（方案 §5.4 第 5 段，所有者批的字）后，最后一段 why 换了新字：加了「截图记账和刷卡记账也都只在手机上办」、
    /// 「截图记账这时给普通的识别草稿」两处，「快捷指令的记账」收窄成「快捷指令里的一句话记账」；段数、标签、先后都没变。
    private static let whyZh = "点「先不用」，掌柜就改用手机自带的 Apple 智能，没有的话掌柜暂时用不了，手记照常；截图记账和刷卡记账也都只在手机上办。同意了但没网时，掌柜不会自己换回手机自带的，而是请你再试一次；截图记账这时给普通的识别草稿。告示的 AI 题、Siri 和快捷指令里的一句话记账不受这个同意影响，仍用手机上的模型。"
    private static let whyEn = "If you tap Not now, the Keeper uses the phone's own Apple Intelligence, and if there isn't one it is simply unavailable for now, while logging by hand works as usual; Scan & Log and card-tap logging stay on the phone too. If you agreed but have no connection, the Keeper doesn't switch to the phone's model by itself; it asks you to try again, and Scan & Log gives a plain recognition draft. The Board's AI task and Log by Sentence in Siri and Shortcuts aren't affected by this consent and still use the model on the phone."

    /// 2026-12-10 起的第 3 段（会发出去的还有）：刷卡定店那句之后多了截图记账那半句（Apple 智能用不了时；方案 §5.0 的字）。
    private static let thirdZh = "会发出去的还有：刷卡记的账，没有规则的商家名和你的店名，给掌柜 AI 定店；截图记账，Apple 智能用不了时，截图里认出的文字和你的店名，给掌柜 AI 读出这一笔（认得出的邮箱、电话、地址和长串号码先在手机上抹掉）。"
    private static let thirdEn = "Also sent: card payments with no rule, merchant name and your shop names, for Keeper AI to pick a shop; and Scan & Log when Apple Intelligence isn't available, the text read from the screenshot and your shop names, for Keeper AI to read the payment (emails, phone numbers, addresses and long numbers the phone recognises are removed first)."

    private func section() throws -> AssistantHelpSection {
        try #require(AssistantHelpIndex.bundled.section("keeper.cloud_consent"))
    }

    @Test func fiveParagraphsInTheRightOrder() throws {
        let s = try section()
        #expect(s.paras.count == 5)
        // 标签：short / follows / follows / why（`build-help.py` 里 short = 「一句话 / IN SHORT」、follows = 「哪些跟着走 / WHAT FOLLOWS IT」、why = 「为什么这样 / WHY」）。
        let labels = s.paras.map { $0.label?.en ?? "" }
        #expect(labels == ["IN SHORT", "WHAT FOLLOWS IT", "WHAT FOLLOWS IT", "WHAT FOLLOWS IT", "WHY"])
        let labelsZh = s.paras.map { $0.label?.zh ?? "" }
        #expect(labelsZh == ["一句话", "哪些跟着走", "哪些跟着走", "哪些跟着走", "为什么这样"])
    }

    @Test func firstParagraphNamesKeeperAIAndTheLastIsTheCurrentWhy() throws {
        let s = try section()
        try #require(s.paras.count == 5)
        #expect(s.paras[0].body.zh == Self.shortZh)
        #expect(s.paras[0].body.en == Self.shortEn)
        #expect(s.paras[4].body.zh == Self.whyZh)
        #expect(s.paras[4].body.en == Self.whyEn)
    }

    /// 第 3 段整段钉原样（截图记账那半句是发给模型的字，也是同意卡第 6 行的帮助版）；第 4 段（不会发的有）开头说截图本身不发。
    /// 第 4 段其余的字归 `R8CConsentHelpUSTests` 钉。
    @Test func thirdParagraphSaysTheScreenshotTextGoesAndTheFourthSaysTheImageDoesNot() throws {
        let s = try section()
        try #require(s.paras.count == 5)
        #expect(s.paras[2].body.zh == Self.thirdZh)
        #expect(s.paras[2].body.en == Self.thirdEn)
        #expect(s.paras[3].body.zh.hasPrefix("不会发的有：整本账、备份、小票照片和截图本身；"))
        #expect(s.paras[3].body.en.hasPrefix("Never sent: the whole ledger, backups, receipt photos and the screenshot itself; "))
    }

    @Test func chineseSaysWhatIsSentAndHowLong() throws {
        let s = try section()
        try #require(s.paras.count == 5)
        let sent = s.paras[1].body.zh
        for word in ["前面几轮", "时区", "主币种", "结账日和这一期", "最近一张小票的编号", "摆着没按的草稿卡", "续费日", "到期日"] {
            #expect(sent.contains(word), "「会发出去」那一段里没有「\(word)」")
        }
        let kept = s.paras[3].body.zh
        for word in ["整本账", "备份", "小票照片", "定位坐标", "只转手，不留", "30 天", "2 年", "不拿去训练模型", "隐私政策"] {
            #expect(kept.contains(word), "「不会发 · 留多久」那一段里没有「\(word)」")
        }
        // 入口的叫法跟设置页最下面那一行一致（`SettingsPage` 的「关于 Smart Tally」）。
        #expect(kept.contains("设置最下面的「关于 Smart Tally」"))
    }

    @Test func englishSaysWhatIsSentAndHowLong() throws {
        let s = try section()
        try #require(s.paras.count == 5)
        let sent = s.paras[1].body.en
        for word in ["earlier turns", "time zone", "home currency", "latest receipt number", "unconfirmed drafts", "renewal or expiry date"] {
            #expect(sent.contains(word), "the \"what is sent\" paragraph is missing \(word)")
        }
        let kept = s.paras[3].body.en
        for word in ["whole ledger", "backups", "receipt photos", "coordinates", "our server keeps none of it", "30 days", "2 years", "Never used for training", "privacy policy"] {
            #expect(kept.contains(word), "the \"never sent · kept for\" paragraph is missing \(word)")
        }
        #expect(kept.contains("About Smart Tally at the bottom of Settings"))
    }

    @Test func paragraphsStayWithinTheCharLimits() throws {
        let s = try section()
        try #require(s.paras.count == 5)
        let limit = AssistantHelpIndex.paraCharLimit
        for (i, p) in s.paras.enumerated() {
            #expect(p.body.zh.count <= limit, "第 \(i + 1) 段中文 \(p.body.zh.count) 字，超过 \(limit)")
            #expect(p.body.en.count <= limit, "paragraph \(i + 1) English is \(p.body.en.count) characters, over \(limit)")
        }
        #expect(s.paras[0].body.zh.count <= 360)
        #expect(s.paras[0].body.en.count <= 360)
    }

    /// 英文里没有弯引号 / 弯撇号（`ST.straightQuotes` 的纪律；帮助正文英文一律直撇号）。
    @Test func englishHasNoCurlyQuotes() throws {
        let s = try section()
        let en = s.paras.map { $0.body.en }.joined(separator: "\n")
        for curly in ["\u{2019}", "\u{2018}", "\u{201C}", "\u{201D}"] {
            #expect(en.contains(curly) == false)
        }
    }
}
