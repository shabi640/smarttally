//
//  AIA3ChatShellTests.swift
//  financeTests · v7 AI 接口批 · 单元 A3 —— 掌柜频道壳：空状态 / 非空的切换、滚动、帮助页的排法、同意卡的字、在想、稿图屏的几轮
//
//  视图本身不在这里量（实拍对稿图，见 docs/v7/ai/A3-NOTES.md ④）；这里测视图读的那几样纯函数和模型。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIA3ChatShellTests {

    // MARK: - 空状态（90）

    @Test func emptyUntilTheFirstTurn() {
        let chat = KeeperChat()
        #expect(chat.isEmpty)                                   // KeeperHome 画 90：招呼 + 六排例句
        let t = chat.begin(said: "星巴克 32", at: MockupFixture.now)
        #expect(!chat.isEmpty)                                  // 有一轮就不画空状态
        #expect(t.scrollsIntoView)
        chat.reset()
        #expect(chat.isEmpty)
    }

    @Test func sixRowsOfExamplesLikeTheMockup() {
        let zh = KeeperFormat.exampleRows(lang: "zh-Hans")
        #expect(zh.map(\.label) == ["记", "问", "看", "改", "办", "为什么"])
        // N5：稿图 90 改版多了三句；第三轮 S2b：「看」那一排多一颗「订阅到哪天」；S4 合线：「记」那一排多一颗「晚饭小李付的，我欠他 24」（S3 留的）
        #expect(zh.map(\.items.count) == [4, 5, 3, 4, 4, 2])
        #expect(zh[2].items.last == "订阅到哪天")
        #expect(zh[0].items == ["星巴克 32", "Nando’s 96 四个人 AA", "AA，小李付的，我欠他 24", "晚饭小李付的，我欠他 24"])
        #expect(zh[3].items == ["把星巴克那笔删了", "这个月 Tesco 都改成日用", "撤销", "咖啡额度改成 150"])
        // 第三轮 S4：六排逐句对过新稿 90（383eaeea）；「为什么」那一排第一颗换成「半夜 1 点记的账算哪天」（F1-5）。
        #expect(zh[1].items == ["这个月咖啡喝了多少", "今年的 Tesco 都列出来", "8 号那天买了什么", "谁还欠我钱", "我还欠谁钱"])
        #expect(zh[2].items == ["上个月的月结单", "钱主要花在哪几类", "订阅到哪天"])
        #expect(zh[4].items == ["帮我收摊", "开一家宠物店", "先还小王 100", "固定账单在哪改"])
        #expect(zh[5].items == ["半夜 1 点记的账算哪天", "这个月为什么比上月多"])
        let en = KeeperFormat.exampleRows(lang: "en")
        #expect(en.map(\.label) == ["Log", "Ask", "See", "Fix", "Do", "Why"])        // UI-SPEC §12.1
        #expect(en[1].items[2] == "What did I buy on the 8th")
        #expect(en[0].items[1] == "Nando's 96 split four ways")
    }

    // MARK: - 滚到底

    @Test func scrollKeyGrowsWithTheConversation() {
        let chat = KeeperChat()
        let empty = KeeperHomeScroll(chat)
        let t = chat.begin(said: "这个月咖啡多少", at: MockupFixture.now)
        let asked = KeeperHomeScroll(chat)
        #expect(asked.isAfter(empty))                           // 多一轮
        t.isThinking = true
        let thinking = KeeperHomeScroll(chat)
        #expect(thinking.isAfter(asked))                        // 在想
        t.isThinking = false
        t.say = KeeperSay("10 张小票")
        let said = KeeperHomeScroll(chat)
        #expect(said.isAfter(thinking))                         // 答句到了
        t.add(.picks(KeeperPicksModel([KeeperChip("上个月呢")])))
        let more = KeeperHomeScroll(chat)
        #expect(more.isAfter(said))                             // 多一块
        #expect(!said.isAfter(more))
        // 稿图 prepare 塞的那一轮不滚。
        chat.begin(said: "稿图", at: MockupFixture.now, scrollsIntoView: false)
        #expect(KeeperHomeScroll(chat).lastScrollsIntoView == false)
    }

    // MARK: - 帮助页（89）

    @Test func helpPageLaysOutASection() {
        let sections = MockupAIA3.helpSections()
        let main = try? #require(sections[MockupAIA3.newDayHelpID])
        guard let main else { return }
        let zh = HelpPageModel.make(main, lang: "zh-Hans", lookup: { sections[$0] })
        // V2A：页顶分组名照打包帮助里这一节的组（稿图 89「HELP · 收摊和日期」）；原来这一节没带组、按 area 印成「口径和日期」。
        #expect(zh.lead == "HELP · 收摊和日期")
        // F1-5：主节讲新规矩（一天 0:00–24:00），标题与正文取打包的帮助；「一句话」是用户选定的句子。
        #expect(zh.title == "半夜记的账算哪天")
        #expect(zh.paras.map(\.label) == ["一句话", "收摊", "哪些跟着走", "想改"])          // 稿图 0a10f38d 的 89（M3）
        #expect(zh.paras.first?.body == "一天从 0 点到 24 点。过了 12 点记的账，算新的一天。")   // 稿图 0a10f38d 的 89（M3 追加）
        #expect(zh.paras.allSatisfy { !$0.body.contains("营业日") && !$0.body.contains("凌晨 4 点") && !$0.body.contains("到 4 点") })
        #expect(zh.related.map(\.title) == ["结账日：一个月从几号开始", "忘了收摊，第二天怎么补"])
        #expect(zh.relatedCount == "2 节")
        #expect(zh.go == HelpPageGo(title: "账本", target: .channel(.ledger)))
        let en = HelpPageModel.make(main, lang: "en", lookup: { sections[$0] })
        #expect(en.lead == "HELP · CLOSING UP AND DATES")                // i18n-en-4.js「HELP · 收摊和日期」
        #expect(en.paras.map(\.label) == ["IN SHORT", "Close up", "WHAT FOLLOWS IT", "TO CHANGE IT"])   // 英文稿就是这样印的
        #expect(en.title == "Which day does a late-night receipt count for")
        #expect(en.paras.first?.body == "A day runs from midnight to midnight. Anything logged after midnight belongs to the new day.")
        #expect(en.relatedCount == "2 notes")
        #expect(en.go?.title == "Ledger")
    }

    @Test func helpPageSkipsMissingRelatedAndCapsAtTwo() {
        func section(_ id: String, related: [String], page: String? = nil) -> AssistantHelpSection {
            AssistantHelpSection(id: id, area: "nope", title: AssistantHelpText(zh: id, en: id),
                                 paras: [AssistantHelpSection.Para(label: nil, body: AssistantHelpText(zh: "正文", en: "Body"))],
                                 page: page, removed: false, keysZh: [], keysEn: [], related: related)
        }
        let all = ["a": section("a", related: ["gone", "b", "c", "d"]), "b": section("b", related: []),
                   "c": section("c", related: []), "d": section("d", related: [])]
        let m = HelpPageModel.make(all["a"]!, lang: "zh-Hans", lookup: { all[$0] })
        #expect(m.related.map(\.id) == ["b", "c"])               // 找不到的跳过、最多两节
        #expect(m.lead == "HELP · 说明")                          // 不认识的 area
        #expect(m.paras.first?.label == nil)
        #expect(m.go == nil)                                     // 没有 page 不画「带我去」
        let one = HelpPageModel.make(section("x", related: ["b"]), lang: "en", lookup: { all[$0] })
        #expect(one.relatedCount == "1 note")
    }

    @Test func helpGoOnlyForPagesWithoutAnID() {
        #expect(HelpPageGo.make("bills", lang: "zh-Hans") == HelpPageGo(title: "固定账单", target: .route(.bills)))
        #expect(HelpPageGo.make("sheet_billing_day", lang: "en") == HelpPageGo(title: "Month start", target: .sheet(.period)))
        #expect(HelpPageGo.make("street", lang: "en")?.target == .channel(.street))
        #expect(HelpPageGo.make("shop", lang: "zh-Hans") == nil)  // 要对象 id 的不画
        #expect(HelpPageGo.make(nil, lang: "zh-Hans") == nil)
        // 去那一页：频道切过去 / 当前频道 push / 开弹层（⛔ 不走深链）。
        let router = AppRouter()
        router.go(.keeper)
        router.push(.help(id: "x"))
        HelpPageGo.make("bills", lang: "zh-Hans")?.go(router)
        #expect(router.path == [.help(id: "x"), .bills])
        HelpPageGo.make("ledger", lang: "zh-Hans")?.go(router)
        #expect(router.channel == .ledger)
    }

    @Test func helpBackLabel() {
        #expect(KeeperFormat.backLabel(path: [.help(id: "a")], channel: .keeper, lang: "zh-Hans") == "掌柜")
        #expect(KeeperFormat.backLabel(path: [.help(id: "a"), .help(id: "b")], channel: .keeper, lang: "en") == "Help")
    }

    // MARK: - 同意卡（88）

    @Test func consentCardWordsComeFromTheCopy() {
        let noAI = KeeperConsentCardModel(onDeviceReady: false)
        let withAI = KeeperConsentCardModel(onDeviceReady: true, heldUtterance: "星巴克 32")
        #expect(KeeperConsentCardText.title(noAI, lang: "zh-Hans") == AssistantConsentCopy.title("zh-Hans"))
        // R7A（2026-11-17）：卡上不带价钱的几行 —— 会发出去 / 不会发 / 留多久 / AI 会出错 / 隐私政策 / 先不用（价钱那行由 `KeeperConsentPriceLine` 插在倒数第二）；
        // R8A（第七轮）：「不会发」和「留多久」中间多一行「发到哪」，共七行。
        let lines = KeeperConsentCardText.lines(noAI, lang: "zh-Hans")
        #expect(lines.map(\.label) == ["会发出去", "不会发", "发到哪", "留多久", "AI 会出错", "隐私政策", "先不用"])
        #expect(lines[6].value == AssistantConsentCopy.declineMeans(onDeviceReady: false, "zh-Hans").value)
        #expect(KeeperConsentCardText.lines(withAI, lang: "zh-Hans")[6].value == AssistantConsentCopy.declineMeans(onDeviceReady: true, "zh-Hans").value)
        #expect(lines[0].value.contains("掌柜查到的账：小票"))      // RULINGS A7：写明查到的小票也会发；H3-85（第四轮 W7）起按类别写全
        #expect(KeeperConsentCardText.answered(.granted, lang: "zh-Hans").contains(AssistantConsentCopy.accept("zh-Hans")))
        #expect(KeeperConsentCardText.answered(.declined, lang: "en").contains(AssistantConsentCopy.decline("en")))
    }

    @Test func consentButtonsGoThroughTheActions() {
        // 卡上两颗钮只调 `KeeperChatActions.shared.answerConsent`（F5 接）。这里接一个假的，看它收到的是哪张卡、哪个答复。
        let saved = KeeperChatActions.shared.answerConsent
        defer { KeeperChatActions.shared.answerConsent = saved }
        var got: [(UUID, Bool)] = []
        KeeperChatActions.shared.answerConsent = { card, granted in got.append((card.id, granted)) }
        let card = KeeperConsentCardModel(onDeviceReady: false)
        let foot = KeeperConsentFoot(model: card, lang: "zh-Hans")
        _ = foot.body                                           // 视图建得起来（没答 ⇒ 两颗钮）
        KeeperChatActions.shared.answerConsent(card, true)
        #expect(got.count == 1 && got[0].0 == card.id && got[0].1)
    }

    // MARK: - 在想

    @Test func thinkingDotsStartWhereTheMockupDoesAndCycle() {
        let base = Date(timeIntervalSinceReferenceDate: 0)
        #expect(KeeperThinkingView.offDot(at: base) == 2)           // 稿图那一帧：第三颗暗
        #expect(KeeperThinkingView.offDot(at: base.addingTimeInterval(0.45)) == 0)
        #expect(KeeperThinkingView.offDot(at: base.addingTimeInterval(0.90)) == 1)
        #expect(KeeperThinkingView.offDot(at: base.addingTimeInterval(1.35)) == 2)
    }

    // MARK: - 稿图屏的几轮（86 / 87 / 88）

    @Test func mockupHelpScreenTurns() throws {
        KeeperChat.shared.reset()
        defer { KeeperChat.shared.reset() }
        MockupAIA3.prepareHelp(lang: "zh-Hans")
        let turns = KeeperChat.shared.turns
        #expect(turns.map(\.said) == ["半夜 1 点记的账算哪天", "固定账单在哪改", "设个 App 锁", "周回顾呢"])
        // 掌柜那一句 = F1-5 用户选定的那句；帮助那一节的「一句话」照新稿 89 另写（M3 追加：两处不再是同一句）
        let rule = AssistantHelpIndex.bundled.section(MockupAIA3.newDayHelpID)?.paras.first?.body.zh
        #expect(turns[0].say?.text == "过了 12 点就算新的一天；想挪回前一天，小票页点时间旁边的「改」。")
        #expect(rule == "一天从 0 点到 24 点。过了 12 点记的账，算新的一天。")
        #expect(turns.allSatisfy { !$0.scrollsIntoView })
        guard case .picks(let full)? = turns[0].blocks.first, case .gostrip(let strip)? = turns[1].blocks.first,
              case .picks(let review)? = turns[3].blocks.first else {
            Issue.record("86 的块不对")
            return
        }
        #expect(full.items.first?.target == .route(.help(id: MockupAIA3.newDayHelpID), channel: nil))
        #expect(strip.target == .route(.bills, channel: nil))
        #expect(strip.sub == KeeperChatCopy.alreadyTookYou("zh-Hans"))
        #expect(turns[2].blocks.isEmpty)                         // 做不到：只说一句
        let saved = StreetClock.now
        defer { StreetClock.now = saved }
        StreetClock.now = { MockupFixture.now }
        #expect(MockupAIA3.lastMonth() == 10)
        #expect(review.items.count == 1)
    }

    @Test func mockupHandoffScreenNumbersComeFromTheFixture() throws {
        let w = try KeeperWorld()
        KeeperChat.shared.reset()
        defer { KeeperChat.shared.reset() }
        MockupAIA3.prepareHandoff(context: w.context, lang: "zh-Hans")
        let turns = KeeperChat.shared.turns
        #expect(turns.count == 3)
        let back = MockupAIA3.repayment(context: w.context, lang: "zh-Hans")
        let open = IOUEngine.owedToMe(context: w.context).filter { $0.currency == "GBP" }
        let total = open.reduce(0) { $0 + $1.remaining }
        #expect(!open.isEmpty)
        // 「钱庄欠我」= 别人一共还欠我的 − 他还的那一张。
        let him = open.first { $0.who == back.who }?.remaining ?? -1
        #expect(back.leftAfter == STMoney.whole(total - him, "GBP"))
        guard case .stub(let paid)? = turns[1].blocks.first, case .stub(let wait)? = turns[2].blocks.first else {
            Issue.record("87 的回执行 / 等着不对")
            return
        }
        #expect(paid.stamp == KeeperChatCopy.stampReceived("zh-Hans"))
        #expect(paid.style == .done)
        #expect(wait.style == .off)
        #expect(wait.title == "结账日 · \(StreetSettings.billingDay) 号 → 20 号")
        #expect(turns[2].say?.text == KeeperChatCopy.busy("zh-Hans"))
    }

    /// 88 只剩一轮：只有同意卡（R7A，2026-11-17：同意卡变长了，「连不上 + 再试一次」那一轮挪到 137；「在想」那一轮第四轮 W7 就搬到了 167；
    /// R8A 第七轮：卡又高了一行，你的一句也不画了，`said` 是空串）。
    /// （这条原来叫 `mockupWaitScreenHasOfflineAndConsent`，钉着两轮；更早叫 `mockupWaitScreenHasThinkingOfflineAndConsent`，钉着三轮。）
    @Test func mockupWaitScreenIsOneTurnWithTheConsentCard() {
        KeeperChat.shared.reset()
        defer { KeeperChat.shared.reset() }
        MockupAIA3.prepareWait(lang: "en")
        let turns = KeeperChat.shared.turns
        #expect(turns.count == 1)
        #expect(turns.contains { $0.isThinking } == false)
        #expect(turns[0].said.isEmpty)
        #expect(KeeperFormat.clock(turns[0].at) == "14:36")
        #expect(turns[0].say == nil)
        #expect(turns[0].blocks.count == 1)
        guard case .consent(let card)? = turns[0].blocks.first else {
            Issue.record("88 的块不对")
            return
        }
        #expect(card.onDeviceReady == true)                      // 新稿 383eaeea：画的是有 Apple 智能、还没订的人（S4）
        #expect(card.decision == nil)
    }
}
