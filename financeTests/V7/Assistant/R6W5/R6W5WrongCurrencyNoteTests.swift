//
//  R6W5WrongCurrencyNoteTests.swift
//  financeTests · v7 AI 接口批 · 第六轮 R6W5：不是主币种的草稿卡，卡下那行小字多半句「币种不对就点「算了」…」（RULINGS H5-121；UI-SPEC §3.25；稿图 197 / 199）
//
//  钉的：
//  · 字：半句中英逐字；接在一句小字后面中文直接接、英文隔一个空格；一步几张卡那一句带 / 不带半句；
//  · 草稿卡（纯函数 `KeeperDraftCardCopy.face` 的 `note`）：主币种是英镑时 ——
//    JPY 店里的一张 = 原句 + 半句（中英整句逐字）；AA（我付的 / 别人付的）、钱庄几种、缺店的（本来没有这行小字）= 只有半句；
//    GBP 的店里一张 = 原句不变；不传 `homeCurrency` = 一个字不变（原句 / nil）；主币种的 AA、钱庄、缺店照旧 nil；
//  · 一步几张卡（`KeeperChatSteps(_, home:)`）：同一步一张 JPY 一张 GBP = 那一句后面带半句；两张都是 GBP = 不带；外币那张已经按了、
//    另一张还摆着 = 照样带；全了结 = 句子收、半句也不在；不传 `home` = 不带；确认小票不算币种。
//  主币种一律用参数显式给（不读设置）；时间一律 `MockupFixture`。
//

import Testing
import Foundation
@testable import finance

@Suite(.v7Serial) @MainActor
struct R6W5WrongCurrencyNoteTests {

    let now = MockupFixture.now
    let foodZh = KeeperDraftCardShop(id: UUID(), name: "吃饭", label: "吃饭铺", icon: "dining")
    let foodEn = KeeperDraftCardShop(id: UUID(), name: "Food", label: "Food shop", icon: "dining")

    static let halfZh = "币种不对就点「算了」，再说一次、带上币种。"
    static let halfEn = "Wrong currency? Tap Cancel and say it once more with the currency."
    static let oldZh = "还没记上。按「付款」才写；想换店、改时间点「改一下」。"
    static let oldEn = "Not logged yet. Nothing is written until you tap Pay; tap Edit to change the shop or time."
    static let stepZh = "几张卡各按各的：按了哪张才写哪张，没按的不写。"
    static let stepEn = "Each card is on its own: only the one you press is written."

    func ramen(_ code: String, shop: KeeperDraftCardShop? = nil) -> ReceiptDraft {
        ReceiptDraft(shopID: shop?.id, merchant: "拉面", amount: 1180, currencyCode: code, date: MockupFixture.date(2026, 11, 24, 8, 30))
    }

    func face(_ d: ReceiptDraft, shop: KeeperDraftCardShop? = nil, lang: String = "zh-Hans", home: String?) -> KeeperDraftCardFace {
        KeeperDraftCardCopy.face(draft: d, shop: shop, learnRule: nil, candidates: [], powerOn: true, now: now, lang: lang,
                                 homeCurrency: home)
    }

    func aa(_ code: String, payer: String? = nil) -> ReceiptDraft {
        ReceiptDraft(shopID: foodZh.id, merchant: "Nando's", amount: 12000, currencyCode: code,
                     date: MockupFixture.date(2026, 11, 22, 19, 40), stickers: [.aa],
                     aa: AASplitDraft.even(total: 12000, people: 4, currency: code, names: payer == nil ? ["阿明", "小周", "Sam"] : [], payer: payer))
    }

    func bank(_ code: String, _ entry: ReceiptEntry) -> ReceiptDraft {
        ReceiptDraft(merchant: "小李", amount: 200, currencyCode: code, date: MockupFixture.date(2026, 11, 24, 8, 30), entry: entry)
    }

    // MARK: 字

    @Test func theHalfSentenceIsVerbatimInBothLanguages() {
        #expect(KeeperChatCopy.wrongCurrencyNote("zh-Hans") == Self.halfZh)
        #expect(KeeperChatCopy.wrongCurrencyNote("en") == Self.halfEn)
    }

    @Test func appendingJoinsDirectlyInChineseAndWithASpaceInEnglish() {
        #expect(KeeperChatCopy.appendingWrongCurrency(to: KeeperChatCopy.draftNote("zh-Hans"), "zh-Hans") == Self.oldZh + Self.halfZh)
        #expect(KeeperChatCopy.appendingWrongCurrency(to: KeeperChatCopy.draftNote("en"), "en") == Self.oldEn + " " + Self.halfEn)
    }

    @Test func theStepNoteTakesTheHalfSentenceOnlyWhenAsked() {
        #expect(KeeperChatCopy.stepNote("zh-Hans", withCurrency: false) == Self.stepZh)
        #expect(KeeperChatCopy.stepNote("en", withCurrency: false) == Self.stepEn)
        #expect(KeeperChatCopy.stepNote("zh-Hans", withCurrency: true) == Self.stepZh + Self.halfZh)
        #expect(KeeperChatCopy.stepNote("en", withCurrency: true) == Self.stepEn + " " + Self.halfEn)
        #expect(KeeperChatCopy.stepNote("zh-Hans") == Self.stepZh, "原来那一支不变")
        #expect(KeeperChatCopy.stepNote("en") == Self.stepEn)
    }

    // MARK: 草稿卡下那行小字

    @Test func aForeignShopCardGetsTheOldSentenceThenTheHalf() {
        #expect(face(ramen("JPY", shop: foodZh), shop: foodZh, home: "GBP").note == Self.oldZh + Self.halfZh)
        #expect(face(ramen("JPY", shop: foodEn), shop: foodEn, lang: "en", home: "GBP").note == Self.oldEn + " " + Self.halfEn)
    }

    @Test func aHomeCurrencyShopCardKeepsTheOldSentence() {
        #expect(face(ramen("GBP", shop: foodZh), shop: foodZh, home: "GBP").note == Self.oldZh)
        #expect(face(ramen("GBP", shop: foodEn), shop: foodEn, lang: "en", home: "GBP").note == Self.oldEn)
        #expect(face(ramen(" gbp "), shop: foodZh, home: "GBP").note == Self.oldZh, "码大小写、空格不影响判断")
    }

    @Test func withoutAHomeCurrencyNothingChanges() {
        #expect(face(ramen("JPY", shop: foodZh), shop: foodZh, home: nil).note == Self.oldZh)
        #expect(face(ramen("JPY", shop: foodEn), shop: foodEn, lang: "en", home: nil).note == Self.oldEn)
        #expect(face(aa("JPY"), shop: foodZh, home: nil).note == nil)
        #expect(face(bank("EUR", .lent), home: nil).note == nil)
        #expect(face(ramen("CNY"), home: nil).note == nil, "缺店")
    }

    @Test func splitDraftsOfAnyPayerGetOnlyTheHalf() {
        let mine = face(aa("JPY"), shop: foodZh, home: "GBP")
        #expect(mine.note == Self.halfZh, "我付的 AA：本来没有这行小字，单印半句")
        let theirs = face(aa("JPY", payer: "小李"), shop: foodZh, home: "GBP")
        #expect(theirs.note == Self.halfZh, "别人付的 AA 一样")
        #expect(face(aa("JPY"), shop: foodEn, lang: "en", home: "GBP").note == Self.halfEn)
        #expect(face(aa("JPY", payer: "Li"), shop: foodEn, lang: "en", home: "GBP").note == Self.halfEn)
    }

    @Test func bankDraftsGetOnlyTheHalf() {
        for entry in [ReceiptEntry.lent, .borrowed, .income, .repaid, .gotBack] {
            #expect(face(bank("EUR", entry), home: "GBP").note == Self.halfZh)
            #expect(face(bank("EUR", entry), lang: "en", home: "GBP").note == Self.halfEn)
        }
    }

    @Test func aMissingShopGetsOnlyTheHalf() {
        let noShop = face(ramen("CNY"), home: "GBP")
        #expect(noShop.signName == nil, "前提：缺店")
        #expect(noShop.note == Self.halfZh)
        #expect(face(ramen("CNY"), lang: "en", home: "GBP").note == Self.halfEn)
    }

    @Test func homeCurrencyDraftsWithoutTheOldSentenceStayWithout() {
        #expect(face(aa("GBP"), shop: foodZh, home: "GBP").note == nil)
        #expect(face(aa("GBP", payer: "小李"), shop: foodZh, home: "GBP").note == nil)
        #expect(face(bank("GBP", .lent), home: "GBP").note == nil)
        #expect(face(ramen("GBP"), home: "GBP").note == nil, "缺店")
    }

    @Test func onlyTheNoteChangesBesidesTheCurrency() {
        let drafts: [(ReceiptDraft, KeeperDraftCardShop?)] = [(ramen("JPY", shop: foodZh), foodZh), (aa("JPY"), foodZh),
                                                                (bank("EUR", .lent), nil), (ramen("CNY"), nil)]
        for (d, shop) in drafts {
            var printed = face(d, shop: shop, home: "GBP")
            #expect(printed.currency != nil, "前提：外币")
            printed.currency = nil
            printed.note = face(d, shop: shop, home: nil).note
            #expect(printed == face(d, shop: shop, home: nil), "别的格（页眉、大数、行、钮）一个字不变")
        }
    }

    // MARK: 一步几张卡那一句

    private func draft(_ step: UUID?, _ id: String, code: String, state: KeeperCardState = .pending) -> KeeperDraftCardModel {
        let card = KeeperDraftCardModel(previewID: id, draft: ReceiptDraft(merchant: "午饭", amount: 15, currencyCode: code, date: now))
        card.stepID = step
        card.state = state
        return card
    }

    private func slip(_ step: UUID?, _ id: String, state: KeeperCardState = .pending) -> KeeperConfirmCardModel {
        let card = KeeperConfirmCardModel(previewID: id, number: AssistantPreviewStore.number(id), title: "咖啡额度 · £120 → £150",
                                          okTitle: "好", okIcon: "check")
        card.stepID = step
        card.state = state
        return card
    }

    @Test func aGroupWithAForeignDraftGetsTheHalfOnItsNote() {
        let step = UUID()
        let a = draft(step, "p_1", code: "JPY"), b = draft(step, "p_2", code: "GBP")
        let steps = KeeperChatSteps([.draft(a), .draft(b)], home: "GBP")
        #expect(steps.noteAfter == [b.id], "句子照旧在最后一张底下")
        #expect(steps.noteWithCurrency == [b.id], "外币那张在前、本币那张在后：半句也跟着句子在最后一张底下")
        let reversed = KeeperChatSteps([.draft(b), .draft(a)], home: "GBP")
        #expect(reversed.noteWithCurrency == [a.id])
    }

    @Test func aGroupOfHomeCurrencyDraftsGetsNoHalf() {
        let step = UUID()
        let a = draft(step, "p_1", code: "GBP"), b = draft(step, "p_2", code: "gbp ")
        let steps = KeeperChatSteps([.draft(a), .draft(b)], home: "GBP")
        #expect(steps.noteAfter == [b.id])
        #expect(steps.noteWithCurrency.isEmpty)
    }

    @Test func theForeignDraftBeingPressedStillCounts() {
        let step = UUID()
        let a = draft(step, "p_1", code: "JPY", state: .applied), b = draft(step, "p_2", code: "GBP")
        let steps = KeeperChatSteps([.draft(a), .draft(b)], home: "GBP")
        #expect(steps.noteAfter == [b.id], "另一张还摆着：句子在")
        #expect(steps.noteWithCurrency == [b.id], "外币那张已经按了也算「里面有别的币种的卡」")
        a.state = .declined
        #expect(KeeperChatSteps([.draft(a), .draft(b)], home: "GBP").noteWithCurrency == [b.id], "算了、过期一样")
        a.state = .expired
        #expect(KeeperChatSteps([.draft(a), .draft(b)], home: "GBP").noteWithCurrency == [b.id])
    }

    @Test func whenEveryCardIsSettledNeitherTheNoteNorTheHalfRemains() {
        let step = UUID()
        let a = draft(step, "p_1", code: "JPY", state: .applied), b = draft(step, "p_2", code: "GBP", state: .declined)
        let steps = KeeperChatSteps([.draft(a), .draft(b)], home: "GBP")
        #expect(steps.noteAfter.isEmpty)
        #expect(steps.noteWithCurrency.isEmpty)
    }

    @Test func withoutAHomeCurrencyTheGroupNeverGetsTheHalf() {
        let step = UUID()
        let a = draft(step, "p_1", code: "JPY"), b = draft(step, "p_2", code: "GBP")
        let steps = KeeperChatSteps([.draft(a), .draft(b)])
        #expect(steps.noteAfter == [b.id], "不传 home：R6C 的行为不变")
        #expect(steps.noteWithCurrency.isEmpty)
        #expect(KeeperChatSteps([.draft(a), .draft(b)], home: nil).noteWithCurrency.isEmpty)
    }

    @Test func aConfirmSlipIsNotACurrencyButItsDraftNeighbourIs() {
        let step = UUID()
        let gbp = draft(step, "p_1", code: "GBP"), jpy = draft(step, "p_3", code: "JPY"), s = slip(step, "p_2")
        #expect(KeeperChatSteps([.draft(gbp), .confirm(s)], home: "GBP").noteWithCurrency.isEmpty, "确认小票不算币种")
        let withForeign = KeeperChatSteps([.draft(jpy), .confirm(s)], home: "GBP")
        #expect(withForeign.noteAfter == [s.id])
        #expect(withForeign.noteWithCurrency == [s.id], "同一步里的草稿卡是外币：半句接在最后一块（确认小票）下面那一句后面")
    }

    @Test func aForeignDraftOutsideTheGroupDoesNotLeakIn() {
        let s1 = UUID(), s2 = UUID()
        let lone = draft(s1, "p_1", code: "JPY")                                         // 自己一步，一张不成组
        let c = draft(s2, "p_2", code: "GBP"), d = draft(s2, "p_3", code: "GBP")
        let steps = KeeperChatSteps([.draft(lone), .draft(c), .draft(d)], home: "GBP")
        #expect(steps.members == [c.id, d.id])
        #expect(steps.noteAfter == [d.id])
        #expect(steps.noteWithCurrency.isEmpty, "别的一步里的外币卡不算这一组的")
        let first = UUID(), second = UUID()
        let e = draft(first, "p_4", code: "JPY", state: .applied), f = draft(first, "p_5", code: "JPY", state: .applied)
        let g = draft(second, "p_6", code: "GBP"), h = draft(second, "p_7", code: "GBP")
        let two = KeeperChatSteps([.draft(e), .draft(f), .draft(g), .draft(h)], home: "GBP")
        #expect(two.noteAfter == [h.id], "前一步全了结：它的句子收了")
        #expect(two.noteWithCurrency.isEmpty, "后一步是本币：不带半句")
    }

    @Test func aSingleDraftIsNotAGroupEvenWhenForeign() {
        let a = draft(UUID(), "p_1", code: "JPY")
        let steps = KeeperChatSteps([.draft(a)], home: "GBP")
        #expect(steps.members.isEmpty)
        #expect(steps.noteAfter.isEmpty)
        #expect(steps.noteWithCurrency.isEmpty)
    }
}
