//
//  AIN5DraftCardTests.swift
//  financeTests · v7 AI 接口批 · 第二轮 N5：方向标 / 方向条的字、草稿卡四种（稿图 78 / 93）、回执章「已 还」、90 的例句
//
//  纯函数，不碰库；时间一律 `MockupFixture.now`（11.24 周二 09:41）。中文对 screens.html，英文对 i18n-en-4.js / i18n-en-5.js。
//

import Testing
import Foundation
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIN5DraftCardTests {

    let now = MockupFixture.now
    let foodZh = KeeperDraftCardShop(id: UUID(), name: "吃饭", label: "吃饭铺", icon: "dining")
    let foodEn = KeeperDraftCardShop(id: UUID(), name: "Food", label: "Food shop", icon: "dining")

    func nandos(_ shop: KeeperDraftCardShop, aa: AASplitDraft, amount: Double = 96) -> ReceiptDraft {
        ReceiptDraft(shopID: shop.id, merchant: "Nando's", amount: amount, currencyCode: "GBP",
                     date: MockupFixture.date(2026, 11, 22, 19, 40), stickers: [.aa], aa: aa)
    }

    // MARK: 方向标

    @Test func directionTagWords() {
        #expect(STDebtDirection.iOwe.word("zh-Hans") == "我欠")
        #expect(STDebtDirection.owedToMe.word("zh-Hans") == "欠我")
        #expect(STDebtDirection.iOwe.word("en") == "I OWE")              // UI-SPEC §12
        #expect(STDebtDirection.owedToMe.word("en") == "OWED TO ME")
        #expect(STDebtDirection.iOwe.tagStyle == .tax)                    // 黑底荧光黄
        #expect(STDebtDirection.owedToMe.tagStyle == .lime)               // 荧光黄底黑字
        let tag = KeeperStubTitleTag(dir: .iOwe, before: "Nando's £24 → 吃饭铺", after: "小李 £24")
        #expect(tag.plain("zh-Hans") == "Nando's £24 → 吃饭铺 我欠 小李 £24")
    }

    // MARK: 78 我付的 AA

    @Test func iPaidSplitMatchesMockup78() {
        let aa = AASplitDraft.even(total: 96, people: 4, currency: "GBP", names: ["阿明", "小周", "Sam"])
        let face = KeeperDraftCardCopy.face(draft: nandos(foodZh, aa: aa), shop: foodZh, learnRule: nil, candidates: [],
                                            powerOn: true, now: now, lang: "zh-Hans")
        #expect(face.headRight == "AA · 4 人 · 我付的")
        #expect(face.amount == "£96.00")
        #expect(face.amountCap == "我付的 · 一共")
        #expect(face.lines.map(\.label) == ["商户"])
        #expect(face.lines.map(\.value) == ["Nando's · 11.22 19:40"])
        let debt = face.debt
        #expect(debt?.dir == .owedToMe)
        #expect(debt?.from.map(\.text) == ["阿明", "小周", "Sam"])
        #expect(debt?.to == STDebtName("我", me: true))
        #expect(debt?.amount == "每人 £24")
        #expect(debt?.cap == "我的那份 £24 记进吃饭铺，电力只扣这个；3 张欠条进钱庄。")
        #expect(debt?.bold == ["£24", "3 张欠条"])
        #expect(face.payTitle == "付款 £96")
        #expect(face.note == nil)

        let en = KeeperDraftCardCopy.face(draft: nandos(foodEn, aa: AASplitDraft.even(total: 96, people: 4, currency: "GBP",
                                                                                      names: ["Ming", "Zhou", "Sam"])),
                                          shop: foodEn, learnRule: nil, candidates: [], powerOn: true, now: now, lang: "en")
        #expect(en.headRight == "Split · 4 people · I paid")
        #expect(en.amountCap == "I paid · total")
        #expect(en.lines.map(\.value) == ["Nando's · 11.22 19:40"])
        #expect(en.debt?.to.text == "me")
        #expect(en.debt?.amount == "£24 each")
        #expect(en.debt?.cap == "My share £24 goes to Food; power only takes this. 3 IOUs go to the Bank.")
        #expect(en.payTitle == "Pay £96")

        // 没说名字：一块名牌「另外 3 个人」；电力没开：不说「电力只扣这个」。
        let anon = KeeperDraftCardCopy.face(draft: nandos(foodZh, aa: AASplitDraft.even(total: 96, people: 4, currency: "GBP")),
                                            shop: foodZh, learnRule: nil, candidates: [], powerOn: false, now: now, lang: "zh-Hans")
        #expect(anon.debt?.from.map(\.text) == ["另外 3 个人"])
        #expect(anon.debt?.cap == "我的那份 £24 记进吃饭铺；3 张欠条进钱庄。")
    }

    // MARK: 93 别人付的 AA

    @Test func someoneElsePaidMatchesMockup93() {
        var aa = AASplitDraft.even(total: 96, people: 4, currency: "GBP", payer: "小李")
        aa.mine = 24
        let face = KeeperDraftCardCopy.face(draft: nandos(foodZh, aa: aa), shop: foodZh, learnRule: nil, candidates: [],
                                            powerOn: true, now: now, lang: "zh-Hans")
        #expect(face.headRight == "AA · 4 人 · 小李付的")
        #expect(face.amount == "£24.00")                                   // 大数是我的那份
        #expect(face.amountCap == "我的那份 · 一共 £96")
        #expect(face.lines.map(\.value) == ["Nando's · 11.22 19:40"])
        #expect(face.debt?.dir == .iOwe)
        #expect(face.debt?.from == [STDebtName("我", me: true)])
        #expect(face.debt?.to.text == "小李")
        #expect(face.debt?.amount == "£24")
        #expect(face.debt?.cap == "小李先付了。£24 记进吃饭铺，电力只扣这个；1 张欠条挂在钱庄「我欠别人」。")
        #expect(face.debt?.bold == ["£24", "1 张欠条"])
        #expect(face.payTitle == "记上 £24")                               // 钱还没出去
        #expect(face.canPay)

        var enAA = AASplitDraft.even(total: 96, people: 4, currency: "GBP", payer: "Li")
        enAA.mine = 24
        let en = KeeperDraftCardCopy.face(draft: nandos(foodEn, aa: enAA), shop: foodEn, learnRule: nil, candidates: [],
                                          powerOn: true, now: now, lang: "en")
        #expect(en.headRight == "Split · 4 people · Li paid")
        #expect(en.amountCap == "my share · total £96")
        #expect(en.debt?.cap == "Li paid first. £24 goes to Food; power only takes this. 1 IOU is kept in the Bank under \"I owe\".")
        #expect(en.payTitle == "Log £24")
        #expect(KeeperDraftCardCopy.collapsedTitle(nandos(foodZh, aa: aa), lang: "zh-Hans") == "Nando's £24.00")
    }

    // MARK: F3-12 只知道我的那份

    @Test func shareOnlyPrintsNoTotalNorPeople() {
        let d = nandos(foodZh, aa: .shareOnly(mine: 24, payer: "小李"), amount: 24)
        let face = KeeperDraftCardCopy.face(draft: d, shop: foodZh, learnRule: nil, candidates: [], powerOn: true, now: now, lang: "zh-Hans")
        #expect(face.headRight == "小李付的 · 钱还没出去")   // S3：稿图 114
        #expect(face.amount == "£24.00")
        #expect(face.amountCap == "我的那份")
        #expect(face.debt?.dir == .iOwe)
        #expect(face.debt?.to.text == "小李")
        #expect(face.payTitle == "记上 £24")
        #expect(face.amountCap?.contains("一共") == false)
        let en = KeeperDraftCardCopy.face(draft: nandos(foodEn, aa: .shareOnly(mine: 24, payer: "Li"), amount: 24), shop: foodEn,
                                          learnRule: nil, candidates: [], powerOn: true, now: now, lang: "en")
        #expect(en.headRight == "Li paid · nothing paid yet")
        #expect(en.amountCap == "my share")
    }

    // MARK: 78 借出 / 93 借入

    @Test func lentAndBorrowedGetTheDirectionBar() {
        let lent = ReceiptDraft(merchant: "小李", amount: 200, currencyCode: "GBP", date: MockupFixture.date(2026, 11, 24, 19, 42), entry: .lent)
        let l = KeeperDraftCardCopy.face(draft: lent, shop: nil, learnRule: nil, candidates: [], powerOn: true, now: now, lang: "zh-Hans")
        #expect(l.headRight == "借出 · 不算花掉 · 不进电力")
        #expect(l.amount == "£200.00")
        #expect(l.amountCap == nil)
        #expect(l.lines.isEmpty)                                            // 「对方」那一行没了
        #expect(l.debt?.dir == .owedToMe)
        #expect(l.debt?.from.map(\.text) == ["小李"])
        #expect(l.debt?.to.me == true)
        #expect(l.debt?.amount == "£200")
        #expect(l.debt?.cap == "今天 19:42 · 1 张欠条进钱庄，还了说「小李还了」。")      // F7-31：不用「他」；稿图 0a10f38d 的 78（M3）
        #expect(l.payTitle == "记上 £200")

        let borrowed = ReceiptDraft(merchant: "小王", amount: 500, currencyCode: "GBP", date: MockupFixture.date(2026, 11, 24, 19, 45),
                                    entry: .borrowed)
        let b = KeeperDraftCardCopy.face(draft: borrowed, shop: nil, learnRule: nil, candidates: [], powerOn: true, now: now, lang: "zh-Hans")
        #expect(b.headRight == "借入 · 不算进账 · 不进电力")                 // 稿图 93
        #expect(b.debt?.dir == .iOwe)
        #expect(b.debt?.from.first?.me == true)
        #expect(b.debt?.to.text == "小王")
        #expect(b.debt?.cap == "今天 19:45 · 1 张欠条挂在钱庄「我欠别人」，还的时候说「还小王 500」。")
        #expect(b.payTitle == "记上 £500")

        var wang = borrowed
        wang.merchant = "Wang"
        let e = KeeperDraftCardCopy.face(draft: wang, shop: nil, learnRule: nil, candidates: [], powerOn: true, now: now, lang: "en")
        #expect(e.headRight == "Borrowed · not income · not power")
        #expect(e.debt?.cap == "Today 19:45 · 1 IOU is kept in the Bank under \"I owe\"; to repay, say \"pay Wang back 500\".")
        var li = lent
        li.merchant = "Li"
        let le = KeeperDraftCardCopy.face(draft: li, shop: nil, learnRule: nil, candidates: [], powerOn: true, now: now, lang: "en")
        #expect(le.debt?.cap == "Today 19:42 · 1 IOU goes to the Bank; when it's repaid, say \"Li paid back\".")

        // 写了备注：只剩备注那一行；还款 / 收回照旧「对方」一行、没有方向条。
        var noted = lent
        noted.note = "说月底还"
        #expect(KeeperDraftCardCopy.face(draft: noted, shop: nil, learnRule: nil, candidates: [], powerOn: true, now: now,
                                         lang: "zh-Hans").lines.map(\.label) == ["备注"])
        var repaid = lent
        repaid.entry = .repaid
        let r = KeeperDraftCardCopy.face(draft: repaid, shop: nil, learnRule: nil, candidates: [], powerOn: true, now: now, lang: "zh-Hans")
        #expect(r.debt == nil)
        #expect(r.lines.map(\.label) == ["对方"])
    }

    // MARK: 回执章 / 撤销之后

    @Test func repaidStampAndUndoneVerb() {
        #expect(KeeperChatCopy.stampRepaid("zh-Hans") == "已 还")
        #expect(KeeperChatCopy.stampRepaid("en") == "PAID")
        #expect(KeeperStubAct.of(stamp: "已 还") == .repaid)
        #expect(KeeperStubAct.of(stamp: "PAID") == .repaid)
        #expect(KeeperStubAct.repaid.did(at: "20:06", "zh-Hans") == "20:06 还的")
        #expect(KeeperStubAct.repaid.did(at: "20:06", "en") == "repaid 20:06")
    }

    @Test func repaidStubCopyMatchesMockup95() {
        let part = AssistantWriteToolsPagesCopy.repaidStub(who: "小王", paid: "£100", left: "£200", "zh-Hans")
        #expect(part.title == "还了 小王 £100 我欠 还剩 £200")
        #expect(part.tag == KeeperStubTitleTag(dir: .iOwe, before: "还了 小王 £100", after: "还剩 £200"))
        let full = AssistantWriteToolsPagesCopy.repaidStub(who: "小李", paid: "£24", left: nil, "zh-Hans")
        #expect(full.title == "还了 小李 £24 · 结清")
        #expect(full.tag == nil)
        let en = AssistantWriteToolsPagesCopy.repaidStub(who: "Wang", paid: "£100", left: "£200", "en")
        #expect(en.tag?.before == "Paid Wang £100")
        #expect(en.tag?.after == "£200 left")
        #expect(AssistantWriteToolsPagesCopy.repaidStub(who: "Li", paid: "£24", left: nil, "en").title == "Paid Li £24 · settled")
        let place = AssistantWriteToolsPagesCopy.placeIOU("zh-Hans")
        #expect(AssistantWriteToolsPagesCopy.repaidSub(time: "20:06", splitSettled: false, merchant: "小王", place: place, verb: "还了", "zh-Hans")
                == "20:06 · 在欠条的弹层上按的「还了」· 不算花掉")
        // F7-30：一次还清 AA 那一份 =「<商户> 那次 AA · 当天已经算过花掉」（不带「那顿」「吃饭」）
        #expect(AssistantWriteToolsPagesCopy.repaidSub(time: "20:07", splitSettled: true, merchant: "Nando's", place: place, verb: "还了", "zh-Hans")
                == "20:07 · Nando's 那次 AA · 当天已经算过花掉")
        #expect(AssistantWriteToolsPagesCopy.repaidSub(time: "20:07", splitSettled: true, merchant: "Nando's",
                                                       place: AssistantWriteToolsPagesCopy.placeIOU("en"), verb: "Paid back", "en")
                == "20:07 · the Nando's split · already counted that day")
        #expect(AssistantWriteToolsPagesCopy.repaidSub(time: "20:06", splitSettled: false, merchant: "Wang",
                                                       place: AssistantWriteToolsPagesCopy.placeIOU("en"), verb: "Paid back", "en")
                == "20:06 · on the IOU sheet · not spending")
        #expect(AssistantWriteToolsPagesCopy.oweStripTitle("小王", "£300", "zh-Hans") == "欠条 · 我欠小王 £300")
        #expect(AssistantWriteToolsPagesCopy.oweStripSub("£100", "zh-Hans") == "填好了 £100 · 点这儿回到那张弹层")
        #expect(AssistantWriteToolsPagesCopy.oweStripSub("£100", "en") == "£100 filled in · tap to go back to the sheet")
        // 一次还清（M3 追加，稿图 0a10f38d 的 95 第二条去处条、i18n-en-7.js）
        #expect(AssistantWriteToolsPagesCopy.oweStripSubFull("£24", "zh-Hans") == "填好了 £24 · 按「还了」才记")
        #expect(AssistantWriteToolsPagesCopy.oweStripSubFull("£24", "en") == "£24 filled in · logged only when you tap Repaid")
    }

    // MARK: 90 例句

    @Test func emptyStateExamplesMatchMockup90() {
        let zh = KeeperFormat.exampleRows(lang: "zh-Hans")
        #expect(zh[0].items.suffix(2) == ["AA，小李付的，我欠他 24", "晚饭小李付的，我欠他 24"])   // 第三轮稿图 7b305159：→ 93 / → 114（S4 合线加后一颗）
        #expect(zh[1].items.suffix(2) == ["谁还欠我钱", "我还欠谁钱"])
        #expect(zh[4].items == ["帮我收摊", "开一家宠物店", "先还小王 100", "固定账单在哪改"])
        let en = KeeperFormat.exampleRows(lang: "en")
        // 英文照英文稿 90（i18n-en-4.js / i18n-en-5.js；第三轮 i18n-en-6.js 的 `egp::`：「I owe Li 24」「My subscription」）
        #expect(en.map(\.items) == [["Coffee 32", "Dinner 96 split four ways", "Split, Li paid, I owe 24", "I owe Li 24"],
                                    ["How much coffee this month", "All of this year's coffee", "What did I buy on the 8th", "Who owes me", "Who do I owe"],
                                    ["Last month's statement", "Where most money goes", "My subscription"],
                                    ["Delete the coffee one", "This month's supermarkets → Grocery", "Undo", "Set coffee limit to 150"],
                                    ["Close up for me", "Open a pet shop", "Pay Wang back 100", "Where are fixed bills"],
                                    ["1 am receipt: which day", "Why is this month higher"]])     // 第三轮 S4：新稿 90（i18n-en-7）
    }
}
