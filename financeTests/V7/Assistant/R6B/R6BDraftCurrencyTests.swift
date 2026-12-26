//
//  R6BDraftCurrencyTests.swift
//  financeTests · v7 AI 接口批 · 第六轮 R6B：草稿卡和回执卡写明币种（稿图 197 / 198 / 199；UI-SPEC §3.25；RULINGS H5-114）
//
//  钉的：
//  · `CurrencyCatalog.draftCardName / receiptName`：四种点名的（人民币 / 日元 / 欧元 / 英镑 ↔ Chinese yuan / Japanese yen / Euro / British pound；
//    回执小字英文用小写短名 yuan / yen / euro / pound，短名表里没有的回空串只印码）、草稿卡表外的 = 系统英文名把最后一个词改小写
//    （设计 11-17 定了，UI-SPEC §3.26 第 4 件）、什么都查不到退成码时名字空（只印码一次）；
//  · 草稿卡（纯函数 `KeeperDraftCardCopy.face`）：不是主币种才有 `currency`；主币种、不传 `homeCurrency`、空码都不印；码大小写与空格不影响判断；
//    店里的一张 / AA（谁付的都算）/ 钱庄五种 / 缺店一样印；除了 `currency` 之外别的格一个字不变；
//  · 回执小字的拼法（`AssistantPreviewCopy.receiptCurrency / paidSub / bankSub / owedShareSub`）：不带币种时逐字同改前；英文「本月」一律 month；
//    别人付的 AA 不是主币种时小字两行（稿图 205，UI-SPEC §3.26 第 5 件）；
//  · 回执卡走真路（登记草稿 → `approve`）：JPY 的店里一张（本期 / 不在本期）/ 钱庄一种带「JPY 日元」+ `subBold`；GBP 的不加；
//    别人付的 AA 外币两行、只有第一行的币种加粗，主币种一行逐字不变；
//    评测出口 `KeeperHeadlessCards.stub` 的 `sub` 是整句、没有多出键；撤销之后的灰纸 `subBold` 为空。
//  主币种一律显式设成 GBP（结束时还原）。时间一律 `MockupFixture`（11.24 周二 09:41）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

// MARK: - 纯函数

@Suite(.v7Serial) @MainActor
struct R6BDraftCurrencyTests {

    let now = MockupFixture.now
    let foodZh = KeeperDraftCardShop(id: UUID(), name: "吃饭", label: "吃饭铺", icon: "dining")
    let foodEn = KeeperDraftCardShop(id: UUID(), name: "Food", label: "Food shop", icon: "dining")
    typealias Tag = KeeperDraftCardFace.CurrencyTag

    func ramen(_ code: String, shop: KeeperDraftCardShop? = nil, amount: Double = 1180) -> ReceiptDraft {
        ReceiptDraft(shopID: shop?.id, merchant: "拉面", amount: amount, currencyCode: code, date: MockupFixture.date(2026, 11, 24, 8, 30))
    }

    func face(_ d: ReceiptDraft, shop: KeeperDraftCardShop? = nil, lang: String = "zh-Hans", home: String?) -> KeeperDraftCardFace {
        KeeperDraftCardCopy.face(draft: d, shop: shop, learnRule: nil, candidates: [], powerOn: true, now: now, lang: lang,
                                 homeCurrency: home)
    }

    // MARK: CurrencyCatalog 的两个名字

    @Test func draftCardNamesForTheFourNamedCurrencies() {
        let zh: [(String, String)] = [("CNY", "人民币"), ("JPY", "日元"), ("EUR", "欧元"), ("GBP", "英镑")]
        for (code, name) in zh { #expect(CurrencyCatalog.draftCardName(code, lang: "zh-Hans") == name) }
        let en: [(String, String)] = [("CNY", "Chinese yuan"), ("JPY", "Japanese yen"), ("EUR", "Euro"), ("GBP", "British pound")]
        for (code, name) in en { #expect(CurrencyCatalog.draftCardName(code, lang: "en") == name) }
        // 码大小写、前后空格不影响
        #expect(CurrencyCatalog.draftCardName(" jpy ", lang: "en") == "Japanese yen")
    }

    @Test func draftCardNameOutsideTheTableLowercasesTheLastWordOfTheSystemName() {
        #expect(CurrencyCatalog.draftCardName("USD", lang: "zh-Hans") == "美元")
        // 系统英文名（en_GB）把最后一个词改小写：设计 11-17 定的规则
        #expect(CurrencyCatalog.draftCardName("USD", lang: "en") == "US dollar")
        #expect(CurrencyCatalog.draftCardName("HKD", lang: "en") == "Hong Kong dollar")
        let xof = CurrencyCatalog.draftCardName("XOF", lang: "en")
        #expect(xof == CurrencyCatalog.lowercasingLastWord(CurrencyCatalog.nameEn("XOF")))
        #expect(!xof.isEmpty)
        // 规则本身：只改最后一个词，按空格切；只有一个词的不动
        #expect(CurrencyCatalog.lowercasingLastWord("Hong Kong Dollar") == "Hong Kong dollar")
        #expect(CurrencyCatalog.lowercasingLastWord("US Dollar") == "US dollar")
        #expect(CurrencyCatalog.lowercasingLastWord("Euro") == "Euro")
        #expect(CurrencyCatalog.lowercasingLastWord("") == "")
        // 点名的四种不变
        #expect(CurrencyCatalog.draftCardName("EUR", lang: "en") == "Euro")
        #expect(CurrencyCatalog.draftCardName("GBP", lang: "en") == "British pound")
    }

    @Test func receiptNamesFollowMockup197() {
        let zh: [(String, String)] = [("CNY", "人民币"), ("JPY", "日元"), ("EUR", "欧元"), ("GBP", "英镑")]
        for (code, name) in zh { #expect(CurrencyCatalog.receiptName(code, lang: "zh-Hans") == name) }
        // 英文：小写短名（`enShort`）
        let en: [(String, String)] = [("CNY", "yuan"), ("JPY", "yen"), ("EUR", "euro"), ("GBP", "pound"), ("USD", "dollar")]
        for (code, name) in en { #expect(CurrencyCatalog.receiptName(code, lang: "en") == name) }
        // 短名表里没有的回空串（调用方只印码）；中文不变
        #expect(CurrencyCatalog.receiptName("XOF", lang: "en") == "")
        #expect(CurrencyCatalog.receiptName("XOF", lang: "zh-Hans") == CurrencyCatalog.nameZh("XOF"))
    }

    @Test func aCodeWithNoNameIsPrintedOnce() {
        for lang in ["zh-Hans", "en"] {
            #expect(CurrencyCatalog.draftCardName("XYZ", lang: lang) == "")
            #expect(CurrencyCatalog.receiptName("XYZ", lang: lang) == "")
        }
        #expect(AssistantPreviewCopy.receiptCurrency("XYZ", home: "GBP", "zh-Hans") == "XYZ")
        #expect(AssistantPreviewCopy.receiptCurrency("xyz", home: "GBP", "en") == "XYZ")
        // 英文短名表里没有的只印码
        #expect(AssistantPreviewCopy.receiptCurrency("XOF", home: "GBP", "en") == "XOF")
        let tag = KeeperDraftCardCopy.currencyTag(draft: ramen("xyz"), home: "GBP", lang: "en")
        #expect(tag == Tag(code: "XYZ", name: ""))
    }

    // MARK: 草稿卡

    @Test func foreignDraftsPrintCodeAndName() {
        let cases: [(String, String, String)] = [("CNY", "人民币", "Chinese yuan"), ("JPY", "日元", "Japanese yen"), ("EUR", "欧元", "Euro")]
        for (code, zh, en) in cases {
            #expect(face(ramen(code, shop: foodZh), shop: foodZh, home: "GBP").currency == Tag(code: code, name: zh))
            #expect(face(ramen(code, shop: foodEn), shop: foodEn, lang: "en", home: "GBP").currency == Tag(code: code, name: en))
        }
    }

    @Test func homeCurrencyDraftsPrintNothing() {
        let d = ramen("GBP", shop: foodZh, amount: 32)
        let withHome = face(d, shop: foodZh, home: "GBP")
        #expect(withHome.currency == nil)
        // 73 一个像素不变：和不传 `homeCurrency` 的整张脸相等
        #expect(withHome == face(d, shop: foodZh, home: nil))
    }

    @Test func homeCurrencyIsTheOneInSettings() {
        // 主币种是日元的人：日元的草稿不印，英镑的草稿印「GBP 英镑」（198 的说明句）
        #expect(face(ramen("JPY", shop: foodZh), shop: foodZh, home: "JPY").currency == nil)
        #expect(face(ramen("GBP", shop: foodZh), shop: foodZh, home: "JPY").currency == Tag(code: "GBP", name: "英镑"))
        #expect(face(ramen("GBP", shop: foodEn), shop: foodEn, lang: "en", home: "JPY").currency == Tag(code: "GBP", name: "British pound"))
    }

    @Test func caseAndSpacesDoNotChangeTheJudgement() {
        #expect(face(ramen(" jpy "), shop: foodZh, home: "GBP").currency == Tag(code: "JPY", name: "日元"))
        #expect(face(ramen("gbp"), shop: foodZh, home: " GBP ").currency == nil)
        #expect(face(ramen("GBP"), shop: foodZh, home: "gbp").currency == nil)
    }

    @Test func noHomeCurrencyOrNoCodeMeansNoLine() {
        #expect(face(ramen("JPY"), shop: foodZh, home: nil).currency == nil)       // 不传 = 和改前一样不印
        #expect(face(ramen(""), shop: foodZh, home: "GBP").currency == nil)        // 草稿的码是空的不印
        #expect(face(ramen("  "), shop: foodZh, home: "GBP").currency == nil)
    }

    @Test func everythingButTheCurrencyStaysTheSame() {
        let nandos = ReceiptDraft(shopID: foodZh.id, merchant: "Nando's", amount: 12000, currencyCode: "JPY",
                                  date: MockupFixture.date(2026, 11, 22, 19, 40), stickers: [.aa],
                                  aa: AASplitDraft.even(total: 12000, people: 4, currency: "JPY", names: ["阿明", "小周", "Sam"]))
        let lent = ReceiptDraft(merchant: "小李", amount: 200, currencyCode: "EUR", date: MockupFixture.date(2026, 11, 24, 8, 30), entry: .lent)
        let drafts: [(ReceiptDraft, KeeperDraftCardShop?)] = [(ramen("JPY", shop: foodZh), foodZh), (nandos, foodZh), (lent, nil), (ramen("CNY"), nil)]
        for (d, shop) in drafts {
            var printed = face(d, shop: shop, home: "GBP")
            #expect(printed.currency != nil)
            // R6W5 之后外币卡卡下的小字多半句「币种不对就点「算了」…」：先确认它在，再把 note 也对齐成不传 home 的那一份，别的格才好整体比。
            let printedNote = printed.note ?? ""
            #expect(printedNote.contains(KeeperChatCopy.wrongCurrencyNote("zh-Hans")))
            printed.currency = nil
            printed.note = face(d, shop: shop, home: nil).note
            #expect(printed == face(d, shop: shop, home: nil))
        }
    }

    @Test func faceEqualityLooksAtTheCurrency() {
        let a = face(ramen("JPY", shop: foodZh), shop: foodZh, home: "GBP")
        var b = a
        #expect(a == b)
        b.currency = Tag(code: "CNY", name: "人民币")
        #expect(a != b)
        b.currency = nil
        #expect(a != b)
    }

    @Test func splitDraftsPrintTheCurrencyAndKeepTheGreyLine() {
        let aa = AASplitDraft.even(total: 12000, people: 4, currency: "JPY", names: ["阿明", "小周", "Sam"])
        let mine = ReceiptDraft(shopID: foodZh.id, merchant: "Nando's", amount: 12000, currencyCode: "JPY",
                                date: MockupFixture.date(2026, 11, 22, 19, 40), stickers: [.aa], aa: aa)
        let paidByMe = face(mine, shop: foodZh, home: "GBP")
        #expect(paidByMe.currency == Tag(code: "JPY", name: "日元"))
        #expect(paidByMe.amount == "¥12,000")
        #expect(paidByMe.amountCap == "我付的 · 一共")             // 灰字照旧在（排在币种这一行下面，视图管）

        let owed = AASplitDraft.even(total: 12000, people: 4, currency: "JPY", payer: "小李")
        var theirs = mine
        theirs.aa = owed
        let paidByOther = face(theirs, shop: foodZh, home: "GBP")
        #expect(paidByOther.currency == Tag(code: "JPY", name: "日元"))
        #expect(paidByOther.amountCap == "我的那份 · 一共 ¥12,000")
        #expect(paidByOther.headRight == "AA · 4 人 · 小李付的")
    }

    @Test func bankDraftsAndMissingShopPrintTheCurrencyToo() {
        for entry in [ReceiptEntry.lent, .borrowed, .income, .repaid, .gotBack] {
            let d = ReceiptDraft(merchant: "小李", amount: 200, currencyCode: "EUR", date: MockupFixture.date(2026, 11, 24, 8, 30), entry: entry)
            let f = face(d, home: "GBP")
            #expect(f.currency == Tag(code: "EUR", name: "欧元"))
            #expect(f.signName == "钱庄")
        }
        // 缺店（85 那种）
        let noShop = face(ramen("CNY"), home: "GBP")
        #expect(noShop.signName == nil)
        #expect(noShop.currency == Tag(code: "CNY", name: "人民币"))
        #expect(noShop.headRight == "先选一家店")
    }

    // MARK: 回执小字的拼法

    @Test func receiptCurrencyOnlyForNonHome() {
        #expect(AssistantPreviewCopy.receiptCurrency("JPY", home: "GBP", "zh-Hans") == "JPY 日元")
        #expect(AssistantPreviewCopy.receiptCurrency("JPY", home: "GBP", "en") == "JPY yen")
        #expect(AssistantPreviewCopy.receiptCurrency("CNY", home: "GBP", "zh-Hans") == "CNY 人民币")
        #expect(AssistantPreviewCopy.receiptCurrency("CNY", home: "GBP", "en") == "CNY yuan")
        #expect(AssistantPreviewCopy.receiptCurrency("GBP", home: "GBP", "zh-Hans") == nil)
        #expect(AssistantPreviewCopy.receiptCurrency(" gbp ", home: "GBP", "en") == nil)
        #expect(AssistantPreviewCopy.receiptCurrency("GBP", home: "JPY", "zh-Hans") == "GBP 英镑")
    }

    @Test func paidSubWithoutCurrencyIsWordForWordTheOldOne() {
        #expect(AssistantPreviewCopy.paidSub(number: 412, time: "14:03", monthTotal: "£73.80", "zh-Hans") == "No.0412 · 14:03 · 本月 £73.80")
        #expect(AssistantPreviewCopy.paidSub(number: 412, time: "14:03", monthTotal: "£73.80", "en") == "No.0412 · 14:03 · month £73.80")
        #expect(AssistantPreviewCopy.paidSub(number: 412, time: "14:03", monthTotal: nil, "zh-Hans") == "No.0412 · 14:03")
        #expect(AssistantPreviewCopy.paidSub(number: 412, time: "14:03", monthTotal: nil, "en") == "No.0412 · 14:03")
        // 显式传 nil 也一样
        #expect(AssistantPreviewCopy.paidSub(number: 412, time: "14:03", monthTotal: "£73.80", currency: nil, "en") == "No.0412 · 14:03 · month £73.80")
    }

    @Test func paidSubWithCurrencyFollowsMockup197() {
        #expect(AssistantPreviewCopy.paidSub(number: 362, time: "12:31", monthTotal: "¥18,400", currency: "JPY 日元", "zh-Hans")
                == "No.0362 · 12:31 · JPY 日元 · 本月 ¥18,400")
        // 英文「本月」一律 month（设计 11-17 定了：照 74；稿图 197 原来的 "this month" 是词典写岔了）
        #expect(AssistantPreviewCopy.paidSub(number: 362, time: "12:31", monthTotal: "¥18,400", currency: "JPY yen", "en")
                == "No.0362 · 12:31 · JPY yen · month ¥18,400")
        // 没有本月合计（不在本期）
        #expect(AssistantPreviewCopy.paidSub(number: 362, time: "12:31", monthTotal: nil, currency: "JPY 日元", "zh-Hans")
                == "No.0362 · 12:31 · JPY 日元")
        #expect(AssistantPreviewCopy.paidSub(number: 362, time: "12:31", monthTotal: nil, currency: "JPY yen", "en")
                == "No.0362 · 12:31 · JPY yen")
    }

    @Test func bankSubIsJustTheTimeUnlessForeign() {
        #expect(AssistantPreviewCopy.bankSub(time: "14:03", "zh-Hans") == "14:03")
        #expect(AssistantPreviewCopy.bankSub(time: "14:03", currency: nil, "en") == "14:03")
        #expect(AssistantPreviewCopy.bankSub(time: "14:03", currency: "JPY 日元", "zh-Hans") == "14:03 · JPY 日元")
        #expect(AssistantPreviewCopy.bankSub(time: "14:03", currency: "JPY yen", "en") == "14:03 · JPY yen")
    }

    @Test func theBoldPartIsASingleRunInTheSub() {
        for (cur, sub) in [("JPY 日元", "No.0362 · 12:31 · JPY 日元 · 本月 ¥18,400"), ("JPY yen", "No.0362 · 12:31 · JPY yen · month ¥18,400"),
                           ("JPY 日元", "AA 4 人 · 小李付的 · JPY 日元\n还了说「还小李 3000 日元」"),
                           ("JPY yen", "split ×4 · Li paid · JPY yen\nto repay say \"pay Li back 3000 yen\"")] {
            let runs = STRich.runs(sub, bold: [cur])
            #expect(runs.filter(\.bold).map(\.text) == [cur])
            #expect(runs.map(\.text).joined() == sub)
        }
    }

    // MARK: 别人付的 AA 的小字（稿图 205，UI-SPEC §3.26 第 5 件）

    @Test func repayNameIsTheShortNameOrTheCode() {
        #expect(AssistantPreviewCopy.repayCurrencyName("JPY", "zh-Hans") == "日元")
        #expect(AssistantPreviewCopy.repayCurrencyName("JPY", "en") == "yen")
        #expect(AssistantPreviewCopy.repayCurrencyName(" cny ", "en") == "yuan")
        #expect(AssistantPreviewCopy.repayCurrencyName("XOF", "en") == "XOF")          // 没有短名：接码
    }

    @Test func owedShareSubForTheHomeCurrencyIsWordForWordTheOldOne() {
        #expect(AssistantPreviewCopy.owedShareSub(people: 4, payer: "小李", say: "24", "zh-Hans") == "AA 4 人 · 小李付的 · 还了说「还小李 24」")
        #expect(AssistantPreviewCopy.owedShareSub(people: nil, payer: "小李", say: "24", "zh-Hans") == "AA · 小李付的 · 还了说「还小李 24」")
        #expect(AssistantPreviewCopy.owedShareSub(people: 4, payer: "Li", say: "24", "en") == "split ×4 · Li paid · to repay say \"pay Li back 24\"")
        // 显式传 nil 也一样，一行
        let sub = AssistantPreviewCopy.owedShareSub(people: 4, payer: "Li", say: "24", currency: nil, repayName: nil, "en")
        #expect(sub == "split ×4 · Li paid · to repay say \"pay Li back 24\"")
        #expect(sub.contains("\n") == false)
    }

    @Test func owedShareSubForAForeignCurrencyIsTwoLines() {
        #expect(AssistantPreviewCopy.owedShareSub(people: 4, payer: "小李", say: "3000", currency: "JPY 日元", repayName: "日元", "zh-Hans")
                == "AA 4 人 · 小李付的 · JPY 日元\n还了说「还小李 3000 日元」")
        #expect(AssistantPreviewCopy.owedShareSub(people: 4, payer: "Li", say: "3000", currency: "JPY yen", repayName: "yen", "en")
                == "split ×4 · Li paid · JPY yen\nto repay say \"pay Li back 3000 yen\"")
        // 不知道几个人：开头照旧是「AA」/ split
        #expect(AssistantPreviewCopy.owedShareSub(people: nil, payer: "小李", say: "3000", currency: "JPY 日元", repayName: "日元", "zh-Hans")
                == "AA · 小李付的 · JPY 日元\n还了说「还小李 3000 日元」")
        #expect(AssistantPreviewCopy.owedShareSub(people: 1, payer: "Li", say: "3000", currency: "JPY yen", repayName: "yen", "en")
                == "split · Li paid · JPY yen\nto repay say \"pay Li back 3000 yen\"")
        // 短名表里没有的币种：第一行只有码，第二行接码
        #expect(AssistantPreviewCopy.owedShareSub(people: 4, payer: "Li", say: "3000", currency: "XOF", repayName: "XOF", "en")
                == "split ×4 · Li paid · XOF\nto repay say \"pay Li back 3000 XOF\"")
    }

    @Test func theNewScreensAreRegistered() {
        #expect(MockupScreensAIR6B.screens.map(\.id) == ["197-chat-draft-cur", "199-chat-ask-yen", "r6b-stub-cur"])
        let all = MockupScreenRegistry.all().map(\.id)
        #expect(all.contains("197-chat-draft-cur"))
        #expect(all.contains("199-chat-ask-yen"))
        #expect(all.contains("r6b-stub-cur"))
        #expect(Set(all).count == all.count, "稿图屏的 id 有重复")
    }
}

// MARK: - 走真路：登记草稿 → 按「付款」→ 回执卡

@Suite(.v7Serial) @MainActor
struct R6BStubCurrencyTests {

    private func at(_ h: Int, _ m: Int) -> Date { MockupFixture.date(2026, 11, 24, h, m) }

    /// 登记一张草稿卡、按「付款」；回卡和了结的结果。
    private func pay(_ w: AIC1World, _ draft: ReceiptDraft) -> (card: KeeperDraftCardModel, outcome: AssistantPreviewOutcome) {
        let turn = w.chat.begin(said: "", at: w.clock.now, scrollsIntoView: false)
        let card = w.previews.registerDraft(draft, learnRule: nil, utterance: "", context: w.context, now: w.clock.now, lang: w.lang,
                                            turn: turn)
        return (card, w.previews.approve(card.previewID))
    }

    private func ramen(_ w: AIC1World, code: String, amount: Double) throws -> ReceiptDraft {
        let food = try #require(ShopNaming.resolve("Food", context: w.context))
        return ReceiptDraft(shopID: food.id, merchant: w.lang == "en" ? "Ramen" : "拉面", amount: amount, currencyCode: code, date: at(8, 30))
    }

    // MARK: 店里的一张

    @Test func aForeignShopReceiptCarriesTheCurrencyInBold() throws {
        let saved = StreetSettings.homeCurrency
        defer { StreetSettings.homeCurrency = saved }
        let w = try AIC1World()
        StreetSettings.homeCurrency = "GBP"
        let draft = try ramen(w, code: "JPY", amount: 1180)
        let (card, outcome) = pay(w, draft)
        #expect(outcome.status == .applied)
        let stub = try #require(card.outcome)
        let sub = try #require(stub.sub)
        #expect(sub.hasPrefix("No."))
        #expect(sub.contains(" · \(STDates.hm(draft.date)) · JPY 日元 · 本月 ¥"))
        #expect(stub.subBold == ["JPY 日元"])
        #expect(outcome.stub?.subBold == ["JPY 日元"])
        #expect(stub.title.hasPrefix("拉面 ¥1,180 → "))
        // 返回给模型的那一份没有多出东西：回执那一行本来就不进返回
        #expect(outcome.fields["receipt"]?["cur"]?.stringValue == "JPY")
        #expect(outcome.fields.keys.contains("sub") == false)
        #expect(outcome.fields.keys.contains("sub_bold") == false)
    }

    @Test func englishSaysMonthForEveryCurrency() throws {
        let saved = StreetSettings.homeCurrency
        defer { StreetSettings.homeCurrency = saved }
        let w = try AIC1World(lang: "en")
        StreetSettings.homeCurrency = "GBP"
        let draft = try ramen(w, code: "JPY", amount: 1180)
        let (card, _) = pay(w, draft)
        let stub = try #require(card.outcome)
        let sub = try #require(stub.sub)
        #expect(sub.contains(" · \(STDates.hm(draft.date)) · JPY yen · month ¥"))
        #expect(sub.contains("this month") == false)
        #expect(stub.subBold == ["JPY yen"])

        // 主币种的英文照旧是 "month"
        let home = try ramen(w, code: "GBP", amount: 12.5)
        let (homeCard, _) = pay(w, home)
        let homeSub = try #require(homeCard.outcome?.sub)
        #expect(homeSub.contains(" · month £"))
        #expect(homeSub.contains("this month") == false)
        #expect(homeCard.outcome?.subBold == [])

        // 不在本期的（小票日子在上一期）：没有 month 那一截，只到币种
        var old = try ramen(w, code: "JPY", amount: 1180)
        old.date = MockupFixture.date(2026, 10, 20, 12, 31)
        let (oldCard, _) = pay(w, old)
        let oldSub = try #require(oldCard.outcome?.sub)
        #expect(oldSub.hasPrefix("No."))
        #expect(oldSub.hasSuffix(" · \(STDates.hm(old.date)) · JPY yen"))
        #expect(oldSub.contains("month") == false)
        #expect(oldCard.outcome?.subBold == ["JPY yen"])
    }

    @Test func aForeignReceiptOutsideThisPeriodHasNoMonthTotalInChinese() throws {
        let saved = StreetSettings.homeCurrency
        defer { StreetSettings.homeCurrency = saved }
        let w = try AIC1World()
        StreetSettings.homeCurrency = "GBP"
        var old = try ramen(w, code: "JPY", amount: 1180)
        old.date = MockupFixture.date(2026, 10, 20, 12, 31)
        let (card, _) = pay(w, old)
        let sub = try #require(card.outcome?.sub)
        #expect(sub.hasPrefix("No."))
        #expect(sub.hasSuffix(" · \(STDates.hm(old.date)) · JPY 日元"))
        #expect(sub.contains("本月") == false)
        #expect(card.outcome?.subBold == ["JPY 日元"])
    }

    @Test func aHomeCurrencyReceiptIsUnchanged() throws {
        let saved = StreetSettings.homeCurrency
        defer { StreetSettings.homeCurrency = saved }
        let w = try AIC1World()
        StreetSettings.homeCurrency = "GBP"
        let draft = try ramen(w, code: "GBP", amount: 12.5)
        let (card, outcome) = pay(w, draft)
        #expect(outcome.status == .applied)
        let stub = try #require(card.outcome)
        let sub = try #require(stub.sub)
        #expect(sub.hasPrefix("No."))
        #expect(sub.contains(" · \(STDates.hm(draft.date)) · 本月 £"))
        #expect(sub.contains("GBP") == false)
        #expect(stub.subBold == [])
        #expect(outcome.stub?.subBold == [])
    }

    @Test func aForeignSplitIPaidCarriesTheCurrencyToo() throws {
        let saved = StreetSettings.homeCurrency
        defer { StreetSettings.homeCurrency = saved }
        let w = try AIC1World()
        StreetSettings.homeCurrency = "GBP"
        var draft = try ramen(w, code: "JPY", amount: 12000)
        draft.merchant = "Nando's"
        draft.stickers = [.aa]
        draft.aa = AASplitDraft.even(total: 12000, people: 4, currency: "JPY", names: ["阿明", "小周", "Sam"])
        let (card, outcome) = pay(w, draft)
        #expect(outcome.status == .applied)
        let stub = try #require(card.outcome)
        #expect(stub.sub?.contains(" · JPY 日元") == true)
        #expect(stub.subBold == ["JPY 日元"])
    }

    // MARK: 钱庄

    @Test func aForeignBankEntryAddsTheCurrencyAfterTheTime() throws {
        let saved = StreetSettings.homeCurrency
        defer { StreetSettings.homeCurrency = saved }
        for (lang, expected, bold) in [("zh-Hans", "JPY 日元", "JPY 日元"), ("en", "JPY yen", "JPY yen")] {
            let w = try AIC1World(lang: lang)
            StreetSettings.homeCurrency = "GBP"
            for entry in [ReceiptEntry.lent, .income] {
                let draft = ReceiptDraft(merchant: "Li", amount: 20000, currencyCode: "JPY", date: at(8, 30), entry: entry)
                let (card, outcome) = pay(w, draft)
                #expect(outcome.status == .applied)
                let stub = try #require(card.outcome)
                #expect(stub.sub == "\(STDates.hm(draft.date)) · \(expected)")
                #expect(stub.subBold == [bold])
            }
        }
    }

    @Test func aHomeBankEntryKeepsJustTheTime() throws {
        let saved = StreetSettings.homeCurrency
        defer { StreetSettings.homeCurrency = saved }
        let w = try AIC1World()
        StreetSettings.homeCurrency = "GBP"
        let draft = ReceiptDraft(merchant: "小李", amount: 200, currencyCode: "GBP", date: at(8, 30), entry: .lent)
        let (card, outcome) = pay(w, draft)
        #expect(outcome.status == .applied)
        let stub = try #require(card.outcome)
        #expect(stub.sub == STDates.hm(draft.date))
        #expect(stub.subBold == [])
    }

    // MARK: 别人付的 AA（稿图 205）

    private func elsePaid(_ w: AIC1World, code: String, total: Double, payer: String) throws -> ReceiptDraft {
        var draft = try ramen(w, code: code, amount: total)
        draft.merchant = "Ramen"
        draft.stickers = [.aa]
        draft.aa = AASplitDraft.even(total: total, people: 4, currency: code, payer: payer)
        return draft
    }

    @Test func aForeignSplitSomeoneElsePaidIsTwoLinesWithTheCurrencyInBold() throws {
        let saved = StreetSettings.homeCurrency
        defer { StreetSettings.homeCurrency = saved }
        for (lang, payer, expected, bold) in [
            ("zh-Hans", "小李", "AA 4 人 · 小李付的 · JPY 日元\n还了说「还小李 3000 日元」", "JPY 日元"),
            ("en", "Li", "split ×4 · Li paid · JPY yen\nto repay say \"pay Li back 3000 yen\"", "JPY yen"),
        ] {
            let w = try AIC1World(lang: lang)
            StreetSettings.homeCurrency = "GBP"
            let (card, outcome) = pay(w, try elsePaid(w, code: "JPY", total: 12000, payer: payer))
            #expect(outcome.status == .applied)
            let stub = try #require(card.outcome)
            #expect(stub.sub == expected)
            #expect(stub.subBold == [bold])                    // 只有第一行里的币种加粗
            #expect(outcome.stub?.subBold == [bold])
            #expect(outcome.fields["paid_by"]?.stringValue == payer)
        }
    }

    @Test func aHomeCurrencySplitSomeoneElsePaidStaysOneLineWordForWord() throws {
        let saved = StreetSettings.homeCurrency
        defer { StreetSettings.homeCurrency = saved }
        let w = try AIC1World()
        StreetSettings.homeCurrency = "GBP"
        let (card, outcome) = pay(w, try elsePaid(w, code: "GBP", total: 96, payer: "小李"))
        #expect(outcome.status == .applied)
        let stub = try #require(card.outcome)
        #expect(stub.sub == "AA 4 人 · 小李付的 · 还了说「还小李 24」")
        #expect(stub.subBold == [])
        #expect(outcome.stub?.subBold == [])
    }

    // MARK: 评测出口与撤销之后

    @Test func theEvalExportKeepsTheWholeSubAndNoNewKeys() throws {
        let saved = StreetSettings.homeCurrency
        defer { StreetSettings.homeCurrency = saved }
        let w = try AIC1World()
        StreetSettings.homeCurrency = "GBP"
        let allowed: Set<String> = ["block", "stamp", "title", "sub", "gain", "style", "record_id", "undid"]
        // 店里的一张
        let (shopCard, _) = pay(w, try ramen(w, code: "JPY", amount: 1180))
        let shopStub = try #require(shopCard.outcome)
        let shop = try #require(KeeperHeadlessCards.stub(shopStub).objectValue)
        #expect(Set(shop.keys).isSubset(of: allowed))
        #expect(shop["sub"]?.stringValue == shopStub.sub)
        #expect((shop["sub"]?.stringValue ?? "").contains(" · JPY 日元 · "))
        // 别人付的 AA：`sub` 就是那个两行字符串（一个键、一个字符串，没有多出别的键）
        let (aaCard, _) = pay(w, try elsePaid(w, code: "JPY", total: 12000, payer: "小李"))
        let aaStub = try #require(aaCard.outcome)
        let aa = try #require(KeeperHeadlessCards.stub(aaStub).objectValue)
        #expect(Set(aa.keys).isSubset(of: allowed))
        #expect(aa["sub"]?.stringValue == "AA 4 人 · 小李付的 · JPY 日元\n还了说「还小李 3000 日元」")
    }

    @Test func afterUndoTheGreyPaperHasNoBoldPart() throws {
        let saved = StreetSettings.homeCurrency
        defer { StreetSettings.homeCurrency = saved }
        let w = try AIC1World()
        StreetSettings.homeCurrency = "GBP"
        let (card, _) = pay(w, try ramen(w, code: "JPY", amount: 1180))
        let stub = try #require(card.outcome)
        let before = KeeperStubUndone.face(stub, context: w.context, previews: w.previews, lang: "zh-Hans")
        #expect(before.look == .done)
        #expect(before.subBold == ["JPY 日元"])
        #expect(before.sub == stub.sub)

        let recordID = try #require(stub.recordID)
        let record = try #require(HistoryEngine.record(id: recordID, context: w.context))
        _ = try HistoryEngine.undo(record, context: w.context)
        let after = KeeperStubUndone.face(stub, context: w.context, previews: w.previews, lang: "zh-Hans")
        #expect(after.look == .undone)
        #expect(after.subBold == [])
        #expect(after.sub?.contains("JPY") == false)
    }

    @Test func afterUndoTheSplitSomeoneElsePaidGreyPaperHasNeitherTheCurrencyNorTheSecondLine() throws {
        let saved = StreetSettings.homeCurrency
        defer { StreetSettings.homeCurrency = saved }
        let w = try AIC1World()
        StreetSettings.homeCurrency = "GBP"
        let (card, _) = pay(w, try elsePaid(w, code: "JPY", total: 12000, payer: "小李"))
        let stub = try #require(card.outcome)
        let before = KeeperStubUndone.face(stub, context: w.context, previews: w.previews, lang: "zh-Hans")
        #expect(before.look == .done)
        #expect(before.subBold == ["JPY 日元"])
        let recordID = try #require(stub.recordID)
        let record = try #require(HistoryEngine.record(id: recordID, context: w.context))
        _ = try HistoryEngine.undo(record, context: w.context)
        let after = KeeperStubUndone.face(stub, context: w.context, previews: w.previews, lang: "zh-Hans")
        #expect(after.look == .undone)
        #expect(after.subBold == [])
        let sub = after.sub ?? ""
        #expect(sub.contains("JPY") == false)
        #expect(sub.contains("\n") == false)
    }
}
