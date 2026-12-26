//
//  AIA3MapperTests.swift
//  financeTests · v7 AI 接口批 · 单元 A3 —— 掌柜引擎的回法 → 会话流里的块（`KeeperChatMapper`）
//
//  每一档回法各一条：一句话、追问（贴纸、荧光黄那张）、答案（有句首 / 没句首）、草稿（登记预览、卡、候选店、「以后都记到」）、
//  提案（确认小票的号 / 标题 / 你说 / 后果行的强调 / 删除类的页眉与钮 / 删一张时印出那一张）、办不了（要联网 + 钮）。
//  草稿卡「付款」的检查与写入（`KeeperChatDraftPay`）：没写之前库没变、缺店 / 缺金额拒绝、写了一张。
//  库：内存库 + 稿图数据集（`KeeperWorld`），时间显式传 `MockupFixture.now`；服务各建各的（⛔ 不用 `.shared`）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIA3MapperTests {

    private func services() -> AssistantServices { AssistantServices(help: AssistantHelpIndex(sections: [])) }
    private func turn(_ said: String = "这一句") -> KeeperChatTurn { KeeperChat().begin(said: said, at: MockupFixture.now) }
    private func count(_ ctx: ModelContext) -> Int { (try? ctx.fetchCount(FetchDescriptor<Transaction>())) ?? -1 }

    // MARK: - 一句话 / 追问 / 答案

    @Test func sayIsJustALine() throws {
        let w = try KeeperWorld()
        let t = turn()
        KeeperChatMapper.apply(.say("开着，每天 22:00 提醒。"), to: t, services: services(), lang: "zh-Hans",
                               context: w.context, engine: w.engine, now: MockupFixture.now)
        #expect(t.say == KeeperSay("开着，每天 22:00 提醒。"))
        #expect(t.blocks.isEmpty)
    }

    @Test func followUpIsALinePlusChipsWithTheChangingOneLime() throws {
        let w = try KeeperWorld()
        let t = turn()
        KeeperChatMapper.apply(.followUp(question: "记还是问？", chips: ["上个月呢", "额度改成 £150"]), to: t, services: services(),
                               lang: "zh-Hans", context: w.context, engine: w.engine, now: MockupFixture.now)
        #expect(t.say?.text == "记还是问？")
        guard case .picks(let picks)? = t.blocks.first else {
            Issue.record("追问后面没有贴纸")
            return
        }
        #expect(picks.items.map(\.title) == ["上个月呢", "额度改成 £150"])
        #expect(picks.items.map(\.lime) == [false, true])
        #expect(picks.items.first?.target == .say("上个月呢"))
        // 没有贴纸的追问只有一句。
        let bare = turn()
        KeeperChatMapper.followUp("多少钱？", chips: [], to: bare, lang: "zh-Hans")
        #expect(bare.blocks.isEmpty)
    }

    @Test func answerWithALeadSplitsIntoALineAndACard() {
        let ids = (0..<10).map { _ in UUID() }
        let a = KeeperAnswer(k: "COFFEE · 11 月到今天", big: "£73.80",
                             text: "10 张小票，星巴克 7 张。比上月同期多 £6。这家店额度 £120 还剩 £46.20。",
                             receiptIDs: ids, chips: ["上个月呢", "电力还剩多少", "额度改成 £150"])
        let parts = KeeperChatMapper.answerParts(a, lang: "zh-Hans")
        // 掌柜那一句 = 引擎的事实句（稿图 15 的「掌柜一句」）；卡上只印句首加粗那一截（稿图「10 张 · 星巴克 7 张」的位置）。
        #expect(parts.say == KeeperSay(a.text))
        #expect(parts.card.text == KeeperSay("10 张小票", bold: ["10 张小票"]))
        #expect(parts.card.k == "COFFEE · 11 月到今天")
        #expect(parts.card.big == "£73.80")
        #expect(parts.card.receiptIDs == ids)
        #expect(parts.card.total == 10)                         // 「展开 · 还有 7 张」= 10 − 3
        #expect(parts.card.more == nil)
        #expect(parts.card.note == nil)
        #expect(parts.card.chips.map(\.lime) == [false, false, true])
        let t = turn()
        KeeperChatMapper.answer(a, to: t, lang: "zh-Hans")
        #expect(t.say == parts.say)
        #expect(t.blocks.count == 1)
    }

    @Test func answerWithoutALeadKeepsTheSentenceOnTheCard() {
        let a = KeeperAnswer(k: "POWER · 本期", big: "£318", text: "1,200 里还剩 £318，还有 6 天，每天 £53 · 节奏稳。",
                             receiptIDs: [], chips: [])
        let parts = KeeperChatMapper.answerParts(a, lang: "zh-Hans")
        #expect(parts.say == nil)
        #expect(parts.card.text == KeeperSay(a.text))
        #expect(parts.card.total == 0)
    }

    @Test func unavailableNeedsTheCloud() throws {
        let w = try KeeperWorld()
        let t = turn("星巴克 32")
        KeeperChatMapper.apply(.unavailable, to: t, services: services(), lang: "zh-Hans", context: w.context, engine: nil,
                               now: MockupFixture.now)
        #expect(t.say?.text == AssistantConsentCopy.needsCloud("zh-Hans"))
        guard case .needsCloud(let m)? = t.blocks.first else {
            Issue.record("没有「让掌柜联网」")
            return
        }
        #expect(m.utterance == "星巴克 32")
    }

    // MARK: - 草稿 → 草稿卡

    @Test func draftRegistersAPreviewAndAddsTheCardWithoutWriting() throws {
        let w = try KeeperWorld()
        let s = services()
        let coffee = try #require(KeeperFacts.shop(named: "Coffee", context: w.context))
        let d = ReceiptDraft(shopID: coffee.id, merchant: "星巴克", amount: 32, currencyCode: "GBP", date: MockupFixture.now,
                             shopName: "Coffee")
        let before = count(w.context)
        let t = turn("星巴克 32")
        KeeperChatMapper.apply(.draft(d, keeperLine: "带你去咖啡铺，店和时间我填好了，看一眼就付。"), to: t, services: s, lang: "zh-Hans",
                               context: w.context, engine: w.engine, now: MockupFixture.now)
        #expect(t.say?.text == "带你去咖啡铺，店和时间我填好了，看一眼就付。")
        #expect(t.say?.bold.contains("咖啡铺") == true)       // 店名加粗（同 07 页那句的粗法）
        guard case .draft(let card)? = t.blocks.first else {
            Issue.record("没有草稿卡")
            return
        }
        #expect(card.previewID == "p_81")                      // 预览存储发的第一个号
        #expect(card.draft == d)
        #expect(card.learnRule == true)                        // 店里的小票、有商户、有店、不是 AA ⇒ 印「以后都记到」，默认开
        #expect(card.candidateShopIDs.isEmpty)
        #expect(card.utterance == "星巴克 32")
        #expect(card.state == .pending)
        // 评测出口记了一条预览。
        let previews = s.eval.snapshot()["assistant"]?["previews"]?.arrayValue ?? []
        #expect(previews.count == 1)
        #expect(previews.first?["tool"]?.stringValue == "propose_receipt")
        // 没按之前一张都没写。
        #expect(count(w.context) == before)
    }

    @Test func draftWithoutAShopOffersThreeCandidates() throws {
        let w = try KeeperWorld()
        let d = ReceiptDraft(merchant: "花店", amount: 18, currencyCode: "GBP", date: MockupFixture.now)
        let t = turn("给妈妈买花 18")
        KeeperChatMapper.apply(.draft(d, keeperLine: "哪家店？"), to: t, services: services(), lang: "zh-Hans",
                               context: w.context, engine: w.engine, now: MockupFixture.now)
        guard case .draft(let card)? = t.blocks.first else {
            Issue.record("没有草稿卡")
            return
        }
        #expect(card.candidateShopIDs.count == 3)
        #expect(card.learnRule == nil)                          // 没店就不印「以后都记到」
        // 候选店都是开着、不是固定账单的店。
        for id in card.candidateShopIDs {
            let shop = try #require(ShopsEngine.shop(id: id, context: w.context))
            #expect(shop.isClosed == false)
        }
    }

    @Test func bankDraftHasNoLearnRowAndNoCandidates() throws {
        let w = try KeeperWorld()
        let d = ReceiptDraft(merchant: "小李", amount: 200, currencyCode: "GBP", date: MockupFixture.now, entry: .lent)
        let t = turn("借给小李 200")
        KeeperChatMapper.apply(.draft(d, keeperLine: "记成一张欠条，放进钱庄，不算花掉。"), to: t, services: services(),
                               lang: "zh-Hans", context: w.context, engine: w.engine, now: MockupFixture.now)
        guard case .draft(let card)? = t.blocks.first else {
            Issue.record("没有草稿卡")
            return
        }
        #expect(card.learnRule == nil)
        #expect(card.candidateShopIDs.isEmpty)
    }

    // MARK: - 草稿卡「付款」

    @Test func payChecksLikeTheShopPageThenWrites() throws {
        let w = try KeeperWorld()
        let coffee = try #require(KeeperFacts.shop(named: "Coffee", context: w.context))
        // 缺金额、店里的小票缺店：拒绝，一张不写。
        let before = count(w.context)
        let noAmount = KeeperDraftCardModel(previewID: "p_1", draft: ReceiptDraft(shopID: coffee.id, currencyCode: "GBP", date: MockupFixture.now))
        #expect(throws: KeeperChatDraftPay.Refusal.noAmount) { try KeeperChatDraftPay.pay(noAmount, context: w.context, now: MockupFixture.now) }
        let noShop = KeeperDraftCardModel(previewID: "p_2", draft: ReceiptDraft(merchant: "花店", amount: 18, currencyCode: "GBP",
                                                                               date: MockupFixture.now))
        #expect(throws: KeeperChatDraftPay.Refusal.noShop) { try KeeperChatDraftPay.pay(noShop, context: w.context, now: MockupFixture.now) }
        #expect(count(w.context) == before)
        // 选了候选店（改 `draft.shopID`）之后照写。
        noShop.draft.shopID = coffee.id
        let outcome = try KeeperChatDraftPay.pay(noShop, context: w.context, now: MockupFixture.now)
        #expect(outcome.status == .applied)
        #expect(outcome.recordID != nil)
        #expect(count(w.context) == before + 1)
        #expect(outcome.fields["receipt_id"]?.stringValue?.count == 8)
    }

    @Test func showsLearnFollowsTheShopPage() throws {
        let w = try KeeperWorld()
        let coffee = try #require(KeeperFacts.shop(named: "Coffee", context: w.context))
        let base = ReceiptDraft(shopID: coffee.id, merchant: "星巴克", amount: 32, currencyCode: "GBP", date: MockupFixture.now)
        #expect(KeeperChatDraftPay.showsLearn(base, shop: coffee))
        var aa = base
        aa.aa = AASplitDraft.even(total: 96, people: 4, currency: "GBP")
        #expect(!KeeperChatDraftPay.showsLearn(aa, shop: coffee))
        var noMerchant = base
        noMerchant.merchant = "  "
        #expect(!KeeperChatDraftPay.showsLearn(noMerchant, shop: coffee))
        #expect(!KeeperChatDraftPay.showsLearn(base, shop: nil))
    }

    // MARK: - 提案 → 确认小票

    @Test func proposalBecomesAConfirmCard() throws {
        let w = try KeeperWorld()
        let s = services()
        let p = KeeperProposal(id: UUID(), summaryZh: "咖啡铺额度 · £120 → £150", summaryEn: "Coffee limit · £120 → £150",
                               consequences: [], kind: .setLimit(shop: "Coffee", amount: 150),
                               lines: [KeeperLine(label: "每月额度", value: "£120 → £150"),
                                       KeeperLine(label: "本月还剩", value: "£55.20 → £85.20")],
                               utterance: "咖啡额度改成 150")
        let t = turn("咖啡额度改成 150")
        KeeperChatMapper.apply(.proposal(p), to: t, services: s, lang: "zh-Hans", context: w.context, engine: w.engine,
                               now: MockupFixture.now)
        #expect(t.say == nil)                                   // 稿图 92：只有卡
        guard case .confirm(let card)? = t.blocks.first else {
            Issue.record("没有确认小票")
            return
        }
        #expect(card.previewID == "p_81")
        #expect(card.number == "P-81")
        #expect(card.title == "咖啡铺额度 · £120 → £150")
        #expect(card.said == "你说：「咖啡额度改成 150」")
        #expect(card.lines.map(\.label) == ["每月额度", "本月还剩"])
        #expect(card.lines.map(\.emphasis) == ["£150", nil])    // 第一行箭头后面那段强调（稿图 92「£120 → **£150**」）
        #expect(card.tone == .normal)
        #expect(card.okTitle == "好")
        #expect(card.okIcon == "check")
        #expect(card.rows.isEmpty)
        let previews = s.eval.snapshot()["assistant"]?["previews"]?.arrayValue ?? []
        #expect(previews.first?["tool"]?.stringValue == "propose_budget")
        // 英文：「You said: "…"」（直引号）。
        #expect(KeeperChatMapper.confirmSaid(p, lang: "en") == "You said: \"咖啡额度改成 150\"")
    }

    @Test func deleteProposalIsDestructiveAndPrintsTheReceipt() throws {
        let w = try KeeperWorld()
        try MockupFixture.seedAfterKeeperEntry(context: w.context, lang: "zh-Hans")
        let id = MockupFixture.IDs.afterStarbucks
        let p = KeeperProposal(id: UUID(), summaryZh: "删掉这张小票", summaryEn: "Delete this receipt", consequences: ["章 · 这张的 2 个收回"],
                               kind: .delete(receiptID: id), utterance: "删掉刚才那笔")
        let card = KeeperChatMapper.confirmCard(p, previewID: "p_83", context: w.context, lang: "zh-Hans", now: MockupFixture.now)
        #expect(card.tone == .destructive)
        #expect(card.okTitle == KeeperChatCopy.okDelete("zh-Hans"))
        #expect(card.okIcon == "x")
        #expect(card.lines.map(\.value) == ["章 · 这张的 2 个收回"])   // 没有分栏的 lines ⇒ 整句、标签空
        #expect(card.lines.first?.label == "")
        #expect(card.lines.first?.emphasis == nil)
        // 印出那一张：今天的写几点、小字 = 店 · 备注。
        let row = try #require(card.rows.first)
        let tx = try #require((try? w.context.fetch(FetchDescriptor<Transaction>()))?.first { $0.id == id })
        #expect(row.tm == KeeperFormat.logTime(tx.date, now: MockupFixture.now))
        #expect(row.s?.hasPrefix(ShopNaming.displayName(canonical: tx.category, lang: "zh-Hans")) == true)
        #expect(KeeperChatMapper.tool(for: p.kind) == .proposeReceiptEdit)
    }

    @Test func batchMoveSaysHowMany() throws {
        let w = try KeeperWorld()
        let p = KeeperProposal(id: UUID(), summaryZh: "换到日用铺 12 张小票", summaryEn: "Move to Grocery · 12 receipts",
                               consequences: [], kind: .batch(count: 12, token: "t"))
        let card = KeeperChatMapper.confirmCard(p, previewID: "p_90", context: w.context, lang: "zh-Hans", now: MockupFixture.now)
        #expect(card.okTitle == KeeperChatCopy.okMove(12, "zh-Hans"))
        #expect(card.tone == .normal)
        #expect(card.said == nil)                               // 没有原话就不印
        #expect(KeeperChatMapper.tool(for: p.kind) == .proposeBulkEdit)
    }

    @Test func toolNamesAndArrows() {
        #expect(KeeperChatMapper.tool(for: .setPower(1200)) == .proposeBudget)
        #expect(KeeperChatMapper.tool(for: .removeLimit(shop: "Coffee")) == .proposeBudget)
        #expect(KeeperChatMapper.tool(for: .rule(merchant: "Pret", shop: "Coffee")) == .proposeRule)
        #expect(KeeperChatMapper.tool(for: .postDueBill(name: "电费", amount: 68)) == .proposeBill)
        #expect(KeeperChatMapper.tool(for: .sticker(receiptID: UUID(), add: .tax)) == .proposeReceiptEdit)
        #expect(KeeperChatMapper.afterArrow("£32.00 → £23.00") == "£23.00")
        #expect(KeeperChatMapper.afterArrow("剩 £46.20 → £55.20") == "£55.20")
        #expect(KeeperChatMapper.afterArrow("不动") == nil)
        #expect(KeeperChatMapper.afterArrow("£1 → ") == nil)
    }
}
