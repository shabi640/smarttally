//
//  R8CConsentHelpUSTests.swift
//  financeTests · v7 R8C —— 帮助「掌柜的话会发到哪里」（`keeper.cloud_consent`）第 3 段补一句「发到哪」，和同意卡（R8A）说同一件事
//
//  这一节是发给模型的（`help_search` / `help_get` 读它），所以字改了要钉死：四段还是四段（R7D 拆的），只有第 3 段（「不会发的有」那一段）
//  在「地点只发名字。」和「留多久：」之间多了一句「发到哪：…」，别的话一个字没动。原段落文字从 `v7/r7d` 的头 `21e839aa` 的
//  `scripts/v7/ai/help-src/40-keeper.txt` 抄来（逐字）；第 2 段（会发出去的有）整段钉原样。
//  字是领班定的（照同意卡「发到哪」那一行的意思，说美国的 Anthropic 只在美国运行模型、存数据；路上经过 Cloudflare、在离用户最近的机房转发、
//  那个机房不一定在美国）。`AssistantHelp.json` 由 `scripts/v7/ai/build-help.py` 从 `help-src/40-keeper.txt` 生成。
//  量到的字符数（Python `len`，帮助正文不含行首标记）：第 3 段中文 237（原 152 + 插入 85）、英文 595（原 407 + 插入 187 + 一个空格）。
//  2026-11-18 所有者定（总控转述）：同意卡、订阅页、设置小字不点名，说「掌柜 AI」；关于页、帮助照旧点名。同一天在第 2 段（会发出去的有）后面新起一段（刷卡记的账，
//  所有者点过头的字），所以现在是五段：上面说的「第 3 段」现在是第 4 段（`paras[3]`），它的字和字数一个没动，仍点名 Anthropic 与 Cloudflare（帮助照旧点名）。
//

import Testing
import Foundation
@testable import finance

@Suite(.v7Serial) @MainActor
struct R8CConsentHelpUSTests {

    // MARK: - r7d 原来的字（逐字）

    /// 第 2 段（会发出去的有）：R8C 不动它。
    private static let secondZh = "会发出去的有：你说的话（这一句，连同这段对话前面几轮：你说的和掌柜答的）；掌柜为了回答去查到的账（小票：商家、金额、日期、备注、地点名、付款卡名；欠条和上面的人名；固定账单；进账；存钱目标；保修的物品；规则；改动记录；设置）和用到的几个数；每句带的一行背景（日期、时刻和时区，语言，主币种，结账日和这一期，店名，你在看哪一页，最近一张小票的编号，摆着没按的草稿卡）；订阅的状态和续费日（取消了的是到期日）。"
    private static let secondEn = "What is sent: what you say (this message and this chat's earlier turns); the records the Keeper looks up to answer (receipts with their merchant, amount, date, note, place name and card name; IOUs and the names on them; fixed bills; income; savings goals; items under warranty; rules; change history; settings) and the few numbers it uses; context each time (date, time and time zone, language, home currency, period start and dates, shop names, current page, latest receipt number, unconfirmed drafts); and your subscription's status and renewal or expiry date."

    /// 第 3 段（不会发的有 + 留多久 + 隐私政策入口）在 r7d 里是「前半 + 后半」，R8C 在中间插一句：前半停在「地点只发名字。」，后半从「留多久：」起。
    /// 2026-12-10：两种语言的开头换成带「截图本身」的新字（方案 §5.4，所有者批的）；开头以后的字（含「留多久」）逐字没动。
    private static let thirdZhBefore = "不会发的有：整本账、备份、小票照片和截图本身；小票上存的定位坐标也不发，地点只发名字。"
    private static let thirdZhAfter = "留多久：我们的服务器只转手，不留这些内容。Anthropic 那边默认 30 天内删掉；被它的自动审查判成违规的，最长留 2 年；法律要求时会更久。不拿去训练模型。隐私政策的全文在设置最下面的「关于 Smart Tally」里。"
    private static let thirdEnBefore = "Never sent: the whole ledger, backups, receipt photos and the screenshot itself; nor the coordinates saved on a receipt, only the place name. "
    private static let thirdEnAfter = "Kept for: our server keeps none of it. Anthropic deletes it within 30 days by default; up to 2 years if flagged for a policy violation; longer if required by law. Never used for training. The full privacy policy is under About Smart Tally at the bottom of Settings."

    /// R8C 插进去的那一句（中文前后不加空格；英文句前的空格是原来 "only the place name." 后面那个，在 `thirdEnBefore` 的末尾，句后另加一个空格再接 "Kept for:"）。
    private static let insertedZh = "发到哪：美国的 Anthropic，它只在美国的设施上运行模型，数据也存在美国；路上经过 Cloudflare（美国公司），在它离你最近的机房转发，那个机房不一定在美国。"
    private static let insertedEn = "Sent to: Anthropic, which runs the model and stores the data only in the US; on the way it goes through Cloudflare, a US firm, at its data centre nearest you, which may be outside the US."

    private static var thirdZh: String { thirdZhBefore + insertedZh + thirdZhAfter }
    private static var thirdEn: String { thirdEnBefore + insertedEn + " " + thirdEnAfter }

    private func section() throws -> AssistantHelpSection {
        try #require(AssistantHelpIndex.bundled.section("keeper.cloud_consent"))
    }

    // MARK: - 段

    @Test func nowFiveParagraphs() throws {
        let s = try section()
        #expect(s.paras.count == 5)
        let labels = s.paras.map { $0.label?.en ?? "" }
        #expect(labels == ["IN SHORT", "WHAT FOLLOWS IT", "WHAT FOLLOWS IT", "WHAT FOLLOWS IT", "WHY"])
    }

    @Test func secondParagraphIsUnchanged() throws {
        let s = try section()
        try #require(s.paras.count == 5)
        #expect(s.paras[1].body.zh == Self.secondZh)
        #expect(s.paras[1].body.en == Self.secondEn)
    }

    /// 第 3 段 = r7d 原来那段 + 插进去的那句，逐字。这样「留多久」等原有的话一个字没动也钉住了。
    @Test func thirdParagraphIsTheOldOneWithOneSentenceAdded() throws {
        let s = try section()
        try #require(s.paras.count == 5)
        #expect(s.paras[3].body.zh == Self.thirdZh)
        #expect(s.paras[3].body.en == Self.thirdEn)
        // 去掉插进去的那句，剩下的就是 r7d 原来那段（中文原样拼回；英文多出来的那个空格是插入句后面的，一并去掉）。
        #expect(s.paras[3].body.zh.replacingOccurrences(of: Self.insertedZh, with: "") == Self.thirdZhBefore + Self.thirdZhAfter)
        #expect(s.paras[3].body.en.replacingOccurrences(of: Self.insertedEn + " ", with: "") == Self.thirdEnBefore + Self.thirdEnAfter)
    }

    /// 第 3 段（现在的第 4 段）里先后：不会发的有 < 发到哪 < 留多久。
    @Test func sentToComesBetweenNeverSentAndKeptFor() throws {
        let s = try section()
        try #require(s.paras.count == 5)
        let zh = s.paras[3].body.zh
        let a = try #require(zh.range(of: "不会发的有"))
        let b = try #require(zh.range(of: "发到哪："))
        let c = try #require(zh.range(of: "留多久："))
        #expect(a.lowerBound < b.lowerBound)
        #expect(b.lowerBound < c.lowerBound)
        let en = s.paras[3].body.en
        let ea = try #require(en.range(of: "Never sent:"))
        let eb = try #require(en.range(of: "Sent to:"))
        let ec = try #require(en.range(of: "Kept for:"))
        #expect(ea.lowerBound < eb.lowerBound)
        #expect(eb.lowerBound < ec.lowerBound)
    }

    /// 说的是美国和 Cloudflare：收的一方在美国、路上经过 Cloudflare（美国公司）、转发的机房不一定在美国。
    @Test func sayUSAndCloudflare() throws {
        let s = try section()
        try #require(s.paras.count == 5)
        let zh = s.paras[3].body.zh
        for word in ["美国的 Anthropic", "数据也存在美国", "Cloudflare（美国公司）", "离你最近的机房", "不一定在美国"] {
            #expect(zh.contains(word), "第 4 段（原来的第 3 段）中文里没有「\(word)」")
        }
        let en = s.paras[3].body.en
        for word in ["Anthropic, which runs the model and stores the data only in the US", "Cloudflare, a US firm", "data centre nearest you", "may be outside the US"] {
            #expect(en.contains(word), "paragraph 4 (the old third) English is missing \(word)")
        }
    }

    // MARK: - 字数、引号

    /// 第 3 段（现在的第 4 段）量到的字符数（2026-12-10 换了开头：Python `len`，`build-help.py` 校验时同一个数）：中文 242、英文 595（上限 `AssistantHelpIndex.paraCharLimit` = 600）。
    @Test func paragraphsStayWithinTheCharLimit() throws {
        let s = try section()
        try #require(s.paras.count == 5)
        let limit = AssistantHelpIndex.paraCharLimit
        for (i, p) in s.paras.enumerated() {
            #expect(p.body.zh.count <= limit, "第 \(i + 1) 段中文 \(p.body.zh.count) 字，超过 \(limit)")
            #expect(p.body.en.count <= limit, "paragraph \(i + 1) English is \(p.body.en.count) characters, over \(limit)")
        }
        #expect(s.paras[3].body.zh.count == 242)
        #expect(s.paras[3].body.en.count == 595)
    }

    /// 英文里没有弯引号 / 弯撇号（帮助正文英文一律直撇号）。
    @Test func englishHasNoCurlyQuotes() throws {
        let s = try section()
        let en = s.paras.map { $0.body.en }.joined(separator: "\n")
        for curly in ["\u{2019}", "\u{2018}", "\u{201C}", "\u{201D}"] {
            #expect(en.contains(curly) == false)
        }
    }
}
