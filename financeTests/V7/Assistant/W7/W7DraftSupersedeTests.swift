//
//  W7DraftSupersedeTests.swift
//  financeTests · v7 AI 接口批 · 第四轮 W7 之后（总控 11-14 转来的那一件）：同一句话里模型提的几张草稿互不顶掉
//
//  现象（文件桥十题试跑 trial-03）：「午饭 15，咖啡 3.5」—— 模型一步提了两张 `propose_receipt`；第一张摆着没按（4 分钟到点回 `awaiting_user`），
//  第二张摆出来时第一张被收成「没办 · 下面摆了新的一张，这张收起了」。R1-13「新的一张顶掉旧的」是给改口用的（下一句「改成 35」重提一张），
//  不该落在同一句里的另一笔上。
//  表（`KeeperConversation.retireSuperseded` 的新规矩）：
//    同一步里并排提的几张 ⇒ 都是不同的几笔，互不顶；
//    同一句（同一轮）、后面的步又提一张 ⇒ 只有同一笔的重提（同一种账、同一个币种、同一天、同一个商户 —— 商户两边都写了才算）才顶掉前面那张
//    （一模一样的那种 `propose_receipt` 自己就不摆第二张）；
//    别的轮次提的 ⇒ 照旧顶（R1-13）；—— 第五批 W18（H5-109 第三样）起也只顶同一笔，见 `W18AllAtOnceTests` ⑧ ⑨；
//    W18（H5-112）起同一步的几张一次全摆出来，下面 ① ③ ④′ 里「让第一张先回 awaiting_user、等第二张出来」那一下已经不必要，留着无妨；
//    掌柜引擎那条路摆的草稿（`engineDrafts` / `afterEngineReply`）不动。
//  夹具：F5 的 `F5World`（脚本化假传输 + 规则模型替身）；⛔ 不连网、不出现任何 key、不跑真模型。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct W7DraftSupersedeTests {

    private static func receipt(_ id: String, amount: Double, merchant: String? = nil, shop: String) -> (id: String, name: String, input: AssistantJSON) {
        var input: [String: AssistantJSON] = ["amount": .number(amount), "shop": .string(shop)]
        if let merchant { input["merchant"] = .string(merchant) }
        return (id: id, name: "propose_receipt", input: .object(input))
    }

    /// `cloud` 没给 = 云端那只模型钉成「域外」（抽取那一跳回升级，句子交给工具循环）。
    /// ⚠️ 不能写成默认参数 `= F5SpyModel(…)`：Swift 5 模式下默认参数不在主 actor 上求值，编不过（第一趟红就红在这里）。
    private func world(_ steps: [ScriptedAssistantTransport.Step], cloud: (any KeeperCloudModelPort)? = nil) throws -> F5World {
        let w = try F5World(consent: .granted, steps: steps, cloud: cloud ?? F5SpyModel(route: .outOfScope))
        w.conversation.entitledReader = { true }
        return w
    }

    private func drafts(_ turn: KeeperChatTurn) -> [KeeperDraftCardModel] {
        turn.blocks.compactMap { if case .draft(let card) = $0 { return card } else { return nil } }
    }

    private func rows(_ w: F5World) -> [Transaction] { (try? w.context.fetch(FetchDescriptor<Transaction>())) ?? [] }

    // MARK: - 同一句里的几笔：互不顶

    /// ① 一步里并排两张（试跑 trial-03 原样）：第一张摆着没按（到点 / 让路，回 `awaiting_user`、卡留着），第二张摆出来 ——
    /// 两张都还摆着；两张都按了 ⇒ 记上两张。
    @Test func twoDraftsFromOneStepBothStay() async throws {
        let w = try world([
            ScriptedAssistantTransport.toolUse([Self.receipt("d1", amount: 15, shop: "吃饭"), Self.receipt("d2", amount: 3.5, shop: "咖啡")]),
            ScriptedAssistantTransport.text("两张都摆好了。"),
        ])
        let before = Set(rows(w).map(\.id))
        let turn = await w.submitOnly("午饭 15，咖啡 3.5")
        let first = try #require(drafts(turn).first, "前提：第一张摆出来了")
        w.services.previews.yieldWaiting()                                 // 4 分钟到点 / 用户又说了一句：第一张先回 awaiting_user，卡留着
        await w7Wait { drafts(turn).count == 2 }
        let cards = drafts(turn)
        try #require(cards.count == 2, "前提：第二张摆出来了")
        let second = cards[1]
        #expect(first.state == .pending, "同一步里并排的第二张把第一张顶掉了")
        #expect(second.state == .pending)
        w.services.previews.yieldWaiting()
        await w.settle()
        w.actions.approve(first.previewID)
        w.actions.approve(second.previewID)
        await w.settle()
        #expect(first.state == .applied)
        #expect(second.state == .applied)
        let added = rows(w).filter { !before.contains($0.id) }
        #expect(added.count == 2, "两笔都要：应记上两张")
    }

    /// ② 同一句、第一张到点之后模型下一步才提第二张（不是并排）：第一张照样留着、照样能按。
    @Test func aDraftInALaterStepOfTheSameSentenceKeepsTheFirst() async throws {
        let w = try world([
            ScriptedAssistantTransport.toolUse([Self.receipt("d1", amount: 15, merchant: "面馆", shop: "吃饭")]),
            ScriptedAssistantTransport.toolUse([Self.receipt("d2", amount: 3.5, merchant: "Pret", shop: "咖啡")]),
            ScriptedAssistantTransport.text("两张都摆好了。"),
        ])
        let turn = await w.submitOnly("面馆 15，Pret 3.5")
        let first = try #require(drafts(turn).first)
        w.services.previews.yieldWaiting()
        await w7Wait { drafts(turn).count == 2 }
        try #require(drafts(turn).count == 2, "前提：第二张摆出来了")
        #expect(first.state == .pending, "同一句里后面那一步的另一笔把第一张顶掉了")
        w.services.previews.yieldWaiting()
        await w.settle()
        w.actions.approve(first.previewID)
        #expect(first.state == .applied)
    }

    /// ③ 第一张付了，第二张照常摆、照常付（原来就这样：付过的那张不算还摆着）。
    @Test func payingTheFirstThenTheSecondStillShows() async throws {
        let w = try world([
            ScriptedAssistantTransport.toolUse([Self.receipt("d1", amount: 15, shop: "吃饭"), Self.receipt("d2", amount: 3.5, shop: "咖啡")]),
            ScriptedAssistantTransport.text("都记好了。"),
        ])
        let before = Set(rows(w).map(\.id))
        let turn = await w.submitOnly("午饭 15，咖啡 3.5")
        let first = try #require(drafts(turn).first)
        w.actions.approve(first.previewID)
        await w7Wait { drafts(turn).count == 2 }
        try #require(drafts(turn).count == 2)
        let second = drafts(turn)[1]
        #expect(first.state == .applied)
        #expect(second.state == .pending)
        w.actions.approve(second.previewID)
        await w.settle()
        #expect(second.state == .applied)
        #expect(rows(w).filter { !before.contains($0.id) }.count == 2)
    }

    // MARK: - 照旧顶的

    /// ④ 同一句里后面一步又提了同一个商户、同一天的一张（改了数）：当成同一笔的重提，顶掉前面那张（R1-13 照旧）。
    /// （一模一样的那种到不了这里：`propose_receipt` 自己就不摆第二张 —— 红的那一趟这一条写的是一模一样的重提，实测只摆出一张。）
    @Test func aReproposalOfTheSameEntryInALaterStepRetiresTheFirst() async throws {
        let w = try world([
            ScriptedAssistantTransport.toolUse([Self.receipt("d1", amount: 3.5, merchant: "Pret", shop: "咖啡")]),
            ScriptedAssistantTransport.toolUse([Self.receipt("d2", amount: 4.6, merchant: "Pret", shop: "咖啡")]),
            ScriptedAssistantTransport.text("摆好了。"),
        ])
        let turn = await w.submitOnly("Pret 那杯")
        let first = try #require(drafts(turn).first)
        w.services.previews.yieldWaiting()
        await w7Wait { drafts(turn).count == 2 }
        try #require(drafts(turn).count == 2)
        #expect(first.state == .declined, "同一笔的重提应顶掉前面那张")
        #expect(first.outcome?.sub == KeeperConversationCopy.retiredReplaced("zh-Hans"))
        w.services.previews.yieldWaiting()
        await w.settle()
    }

    /// ④′ 同一步里并排提两张同一个商户的（两笔都在 Pret）：并排的是不同的几笔，两张都留。
    @Test func twoDraftsForTheSameMerchantInOneStepBothStay() async throws {
        let w = try world([
            ScriptedAssistantTransport.toolUse([Self.receipt("d1", amount: 3.5, merchant: "Pret", shop: "咖啡"),
                                                Self.receipt("d2", amount: 4.6, merchant: "Pret", shop: "咖啡")]),
            ScriptedAssistantTransport.text("两张都摆好了。"),
        ])
        let turn = await w.submitOnly("Pret 3.5，Pret 4.6")
        let first = try #require(drafts(turn).first)
        w.services.previews.yieldWaiting()
        await w7Wait { drafts(turn).count == 2 }
        try #require(drafts(turn).count == 2)
        #expect(first.state == .pending)
        w.services.previews.yieldWaiting()
        await w.settle()
    }

    /// 判「同一笔的重提」的那张表（`KeeperConversation.sameEntry`）。
    @Test func sameEntryTable() {
        let day = MockupFixture.date(2026, 11, 24, 12, 0)
        func d(_ merchant: String?, _ amount: Double, cur: String = "GBP", entry: ReceiptEntry = .spend, at: Date? = nil) -> ReceiptDraft {
            var draft = ReceiptDraft(shopID: nil, merchant: merchant, amount: amount, currencyCode: cur, date: at ?? day)
            draft.entry = entry
            return draft
        }
        #expect(KeeperConversation.sameEntry(d("Pret", 3.5), d("pret ", 4.6)), "同一个商户、同一天：重提")
        #expect(!KeeperConversation.sameEntry(d("Pret", 3.5), d("Costa", 3.5)), "不同商户：另一笔")
        #expect(!KeeperConversation.sameEntry(d(nil, 15), d(nil, 15)), "商户没写：认不出，当另一笔")
        #expect(!KeeperConversation.sameEntry(d("Pret", 3.5), d("Pret", 3.5, cur: "EUR")), "币种不同：另一笔")
        #expect(!KeeperConversation.sameEntry(d("Pret", 3.5), d("Pret", 3.5, at: MockupFixture.date(2026, 11, 23, 12, 0))), "不同的日子：另一笔")
        #expect(!KeeperConversation.sameEntry(d("工资", 3200, entry: .income), d("工资", 3200)), "账的种类不同：另一笔")
    }

    /// ⑤ 下一句改口（「改成 35」）重提的那张：照旧顶掉它改的那一张（别的轮次提的，R1-13）。
    @Test func aCorrectionInTheNextSentenceStillRetiresTheOldOne() async throws {
        let w = try world([
            ScriptedAssistantTransport.toolUse([Self.receipt("d1", amount: 15, merchant: "面馆", shop: "吃饭")]),
            ScriptedAssistantTransport.text("摆好了。"),
            ScriptedAssistantTransport.toolUse([Self.receipt("d2", amount: 35, merchant: "面馆", shop: "吃饭")]),
            ScriptedAssistantTransport.text("改成 £35 了。"),
        ])
        let one = await w.submitOnly("面馆 15")
        let old = try #require(drafts(one).first)
        let two = await w.submitOnly("改成 35")
        let new = try #require(drafts(two).first)
        #expect(old.state == .declined, "下一句改口重提，旧卡应收起")
        #expect(old.outcome?.sub == KeeperConversationCopy.retiredReplaced("zh-Hans"))
        #expect(new.state == .pending)
        w.services.previews.yieldWaiting()
        await w.settle()
    }

    /// ⑥ 掌柜引擎那条路的草稿不动：引擎自己再摆一张照旧顶掉前一张（`afterEngineReply`）。
    /// 第四轮 W14（RULINGS H4-104）：联网时引擎不再摆草稿卡 —— 原来前半条「引擎（联网）摆的那张还没付、下一句工具循环提了一张 ⇒ 顶掉它」走不到了，删掉；
    /// 后半条挪到没联网那条路（引擎的草稿只剩那里有）。
    @Test func engineDraftsAreHandledAsBefore() async throws {
        let w2 = try F5World(consent: .declined, deviceReady: true, steps: [])
        let a = await w2.say("星巴克 32")
        let cardA = try #require(a.draftCard)
        let b = await w2.say("Pret 5")
        #expect(b.draftCard != nil, "前提：引擎又摆了一张")
        #expect(cardA.state == .declined, "引擎那条路：新的一张照旧顶掉前一张")
    }

    // MARK: - 两张都摆着时停下：那一句说「这两张」

    /// ⑦ 一步两张都摆着时点了停：卡后面那一句说「上面这两张草稿还在，要记就各按各的「付款」。」
    /// W18 改：两张是一起摆出来的，不再先 `yieldWaiting` 让第二张出来（那一下现在会让两张一起回 `awaiting_user`、下一发就发出去了）。
    @Test func stoppingWithTwoDraftsWaitingTalksAboutBoth() async throws {
        let w = try world([
            ScriptedAssistantTransport.toolUse([Self.receipt("d1", amount: 15, shop: "吃饭"), Self.receipt("d2", amount: 3.5, shop: "咖啡")]),
            ScriptedAssistantTransport.text("不该发出去。"),
        ])
        let turn = await w.submitOnly("午饭 15，咖啡 3.5")
        try #require(drafts(turn).count == 2)
        #expect(w.conversation.stopCurrentTurn())
        await w.settle()
        #expect(drafts(turn).allSatisfy { $0.state == .pending }, "停了，两张卡都还摆着")
        #expect(turn.lineTexts == ["后面的停了。上面这两张草稿还在，要记就各按各的「付款」。"])
        #expect(KeeperConversationCopy.stopped(.tapped, pending: .draft(logs: false, count: 2), "en")
                == "The rest was stopped. The two drafts above are still here; tap Pay on each one to log it.")
    }
}
