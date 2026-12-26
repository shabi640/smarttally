//
//  AIA1DraftCardCopyTests.swift
//  financeTests · v7 AI 接口批 · 单元 A1：草稿卡上的字（`KeeperDraftCardCopy`）
//
//  对稿图 73 / 78 / 85（screens.html 与 i18n-en-4.js）：页眉右边、几行、AA 框、大钮、卡下小字；`learnRule == nil` 不印「以后」那一行。
//  纯函数，不碰库；时间一律 `MockupFixture.now`（11.24 周二 09:41）。
//

import Testing
import Foundation
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIA1DraftCardCopyTests {

    let now = MockupFixture.now
    let coffeeZh = KeeperDraftCardShop(id: UUID(), name: "咖啡", label: "咖啡铺", icon: "cup")
    let coffeeEn = KeeperDraftCardShop(id: UUID(), name: "Coffee", label: "Coffee shop", icon: "cup")
    let foodZh = KeeperDraftCardShop(id: UUID(), name: "吃饭", label: "吃饭铺", icon: "dining")
    let foodEn = KeeperDraftCardShop(id: UUID(), name: "Food", label: "Food shop", icon: "dining")

    func starbucks(_ shop: KeeperDraftCardShop?, merchant: String = "星巴克") -> ReceiptDraft {
        ReceiptDraft(shopID: shop?.id, merchant: merchant, amount: 32, currencyCode: "GBP",
                     date: MockupFixture.date(2026, 11, 24, 14, 3))
    }

    // MARK: 73 店里的一张

    @Test func plainSpendMatchesMockup73() {
        let face = KeeperDraftCardCopy.face(draft: starbucks(coffeeZh), shop: coffeeZh, learnRule: true, candidates: [],
                                            powerOn: true, now: now, lang: "zh-Hans")
        #expect(face.headLeft == "DRAFT · 草稿")
        #expect(face.headRight == "还没付款")
        #expect(face.signName == "咖啡")
        #expect(face.signIcon == "cup")
        #expect(face.amount == "£32.00")
        #expect(face.lines.map(\.label) == ["商户", "时间", "备注", "以后"])
        #expect(face.lines.map(\.value) == ["星巴克", "今天 14:03", "写一句（可不写，写了多一个章）", "星巴克都记到咖啡铺"])
        #expect(face.lines[2].placeholder)
        #expect(face.lines[3].learn)
        #expect(face.debt == nil)
        #expect(face.payTitle == "付款 £32.00")
        #expect(face.payIcon == "check")
        #expect(face.canPay)
        #expect(face.note == "还没记上。按「付款」才写；想换店、改时间点「改一下」。")
    }

    @Test func plainSpendEnglish() {
        let face = KeeperDraftCardCopy.face(draft: starbucks(coffeeEn, merchant: "Starbucks"), shop: coffeeEn, learnRule: false,
                                            candidates: [], powerOn: true, now: now, lang: "en")
        #expect(face.headLeft == "DRAFT")
        #expect(face.headRight == "NOT PAID YET")
        #expect(face.lines.map(\.label) == ["Place", "Time", "Note", "Always"])
        #expect(face.lines[1].value == "Today 14:03")
        #expect(face.lines[3].value == "Starbucks → Coffee")
        #expect(face.payTitle == "Pay £32.00")
    }

    @Test func learnRuleNilPrintsNoAlwaysLine() {
        let face = KeeperDraftCardCopy.face(draft: starbucks(coffeeZh), shop: coffeeZh, learnRule: nil, candidates: [],
                                            powerOn: true, now: now, lang: "zh-Hans")
        #expect(face.lines.contains { $0.learn } == false)
        #expect(face.lines.map(\.label) == ["商户", "时间", "备注"])
    }

    @Test func writtenNoteIsPrintedNotPlaceholder() {
        var d = starbucks(coffeeZh)
        d.note = "下午和同事"
        let face = KeeperDraftCardCopy.face(draft: d, shop: coffeeZh, learnRule: nil, candidates: [], powerOn: true, now: now, lang: "zh-Hans")
        let note = face.lines.first { $0.label == "备注" }
        #expect(note?.value == "下午和同事")
        #expect(note?.placeholder == false)
    }

    @Test func stickersOtherThanAAGetOneLine() {
        var d = starbucks(coffeeZh)
        d.stickers = [.tax, .aa, .online]
        let face = KeeperDraftCardCopy.face(draft: d, shop: coffeeZh, learnRule: nil, candidates: [], powerOn: true, now: now, lang: "zh-Hans")
        #expect(face.lines.last?.label == "贴纸")
        #expect(face.lines.last?.value == "税 · 线上")
    }

    // MARK: 78 AA

    func nandos(_ shop: KeeperDraftCardShop, names: [String]) -> ReceiptDraft {
        ReceiptDraft(shopID: shop.id, merchant: "Nando's", amount: 96, currencyCode: "GBP",
                     date: MockupFixture.date(2026, 11, 22, 19, 40), stickers: [.aa],
                     aa: AASplitDraft.even(total: 96, people: 4, currency: "GBP", names: names))
    }

    @Test func aaMatchesMockup78() {
        let face = KeeperDraftCardCopy.face(draft: nandos(foodZh, names: ["阿明", "小周", "Sam"]), shop: foodZh, learnRule: nil,
                                            candidates: [], powerOn: true, now: now, lang: "zh-Hans")
        #expect(face.headRight == "AA · 4 人 · 我付的")
        #expect(face.amount == "£96.00")
        // N5（稿图 78 改版）：商户和时间并成一行、AA 的灰底框换成方向条（字的细节钉在 AIN5DraftCardTests）。
        #expect(face.lines.map(\.label) == ["商户"])
        #expect(face.lines[0].value == "Nando's · 11.22 19:40")
        #expect(face.debt?.cap == "我的那份 £24 记进吃饭铺，电力只扣这个；3 张欠条进钱庄。")
        #expect(face.debt?.bold == ["£24", "3 张欠条"])
        #expect(face.payTitle == "付款 £96")
        #expect(face.note == nil)
    }

    @Test func aaEnglishAndWithoutNamesOrPower() {
        let en = KeeperDraftCardCopy.face(draft: nandos(foodEn, names: ["Ming", "Zhou", "Sam"]), shop: foodEn, learnRule: nil,
                                          candidates: [], powerOn: true, now: now, lang: "en")
        #expect(en.headRight == "Split · 4 people · I paid")
        #expect(en.debt?.cap == "My share £24 goes to Food; power only takes this. 3 IOUs go to the Bank.")
        #expect(en.payTitle == "Pay £96")
        let anon = KeeperDraftCardCopy.face(draft: nandos(foodZh, names: []), shop: foodZh, learnRule: nil,
                                            candidates: [], powerOn: false, now: now, lang: "zh-Hans")
        #expect(anon.debt?.cap == "我的那份 £24 记进吃饭铺；3 张欠条进钱庄。")
        #expect(anon.debt?.from.map(\.text) == ["另外 3 个人"])
    }

    // MARK: 78 借出（钱庄的那几种）

    @Test func lentMatchesMockup78() {
        let d = ReceiptDraft(merchant: "小李", amount: 200, currencyCode: "GBP", date: MockupFixture.date(2026, 11, 24, 19, 42), entry: .lent)
        let face = KeeperDraftCardCopy.face(draft: d, shop: nil, learnRule: true, candidates: [], powerOn: true, now: now, lang: "zh-Hans")
        #expect(face.headRight == "借出 · 不算花掉 · 不进电力")
        #expect(face.signName == "钱庄")
        #expect(face.signIcon == "swap")
        #expect(face.amount == "£200.00")
        // N5（稿图 78 改版）：「对方」那一行没了 —— 人在方向条的名牌上、时间在方向条那一句里。
        #expect(face.lines.isEmpty)
        #expect(face.debt?.cap == "今天 19:42 · 1 张欠条进钱庄，还了说「小李还了」。")      // F7-31；稿图 0a10f38d 的 78（M3）
        #expect(face.payTitle == "记上 £200")
        #expect(face.canPay)
        #expect(face.note == nil)

        var en = d
        en.merchant = "Li"
        let e = KeeperDraftCardCopy.face(draft: en, shop: nil, learnRule: nil, candidates: [], powerOn: true, now: now, lang: "en")
        #expect(e.headRight == "Lent · not spending · not power")
        #expect(e.debt?.from.map(\.text) == ["Li"])
        #expect(e.payTitle == "Log £200")
    }

    @Test func otherBankEntriesHaveTheirOwnHead() {
        let base = ReceiptDraft(merchant: "小王", amount: 50, currencyCode: "GBP", date: now)
        // N5：借入照稿图 93 写「借入 · 不算进账 · 不进电力」（原来与另外三种同一句「不算花掉」）。
        let heads: [(ReceiptEntry, String)] = [(.borrowed, "借入 · 不算进账 · 不进电力"), (.repaid, "还款 · 不算花掉 · 不进电力"),
                                               (.gotBack, "收回 · 不算花掉 · 不进电力"), (.income, "进账 · 不算花掉 · 不进电力")]
        for (entry, head) in heads {
            var d = base
            d.entry = entry
            let face = KeeperDraftCardCopy.face(draft: d, shop: nil, learnRule: nil, candidates: [], powerOn: true, now: now, lang: "zh-Hans")
            #expect(face.headRight == head)
            #expect(face.payTitle == "记上 £50")
        }
        var income = base
        income.entry = .income
        let face = KeeperDraftCardCopy.face(draft: income, shop: nil, learnRule: nil, candidates: [], powerOn: true, now: now, lang: "zh-Hans")
        #expect(face.lines[0].label == "来源")
    }

    // MARK: 85 缺店

    @Test func missingShopMatchesMockup85() {
        let cands = [KeeperDraftCardShop(id: UUID(), name: "买买", label: "买买铺", icon: "shopping"),
                     KeeperDraftCardShop(id: UUID(), name: "日用", label: "日用铺", icon: "groceries"),
                     KeeperDraftCardShop(id: UUID(), name: "其他", label: "其他铺", icon: "unfiled")]
        let d = ReceiptDraft(merchant: "花店", amount: 18, currencyCode: "GBP", date: MockupFixture.date(2026, 11, 24, 14, 24))
        let face = KeeperDraftCardCopy.face(draft: d, shop: nil, learnRule: nil, candidates: cands, powerOn: true, now: now, lang: "zh-Hans")
        #expect(face.headRight == "先选一家店")
        #expect(face.signName == nil)
        #expect(face.amount == "£18.00")
        #expect(face.lines.map(\.label) == ["商户", "时间"])
        #expect(face.candidates.map(\.name) == ["买买", "日用", "其他"])
        #expect(face.candidates.contains { $0.selected } == false)
        #expect(face.payTitle == "先选一家店")
        #expect(face.payIcon == nil)
        #expect(face.canPay == false)
        #expect(face.note == nil)

        // 选了一家：大钮亮起来、那颗选中
        var picked = d
        picked.shopID = cands[1].id
        let after = KeeperDraftCardCopy.face(draft: picked, shop: cands[1], learnRule: nil, candidates: cands, powerOn: true,
                                             now: now, lang: "zh-Hans")
        #expect(after.canPay)
        #expect(after.payTitle == "付款 £18.00")
        #expect(after.candidates.map(\.selected) == [false, true, false])
        #expect(after.headRight == "还没付款")
    }

    @Test func noAmountCannotPay() {
        var d = starbucks(coffeeZh)
        d.amount = nil
        let face = KeeperDraftCardCopy.face(draft: d, shop: coffeeZh, learnRule: nil, candidates: [], powerOn: true, now: now, lang: "zh-Hans")
        #expect(face.canPay == false)
        #expect(face.payTitle == "先输入金额")
    }

    @Test func englishListAndCollapsedTitle() {
        #expect(KeeperDraftCardCopy.englishList(["Ming"]) == "Ming")
        #expect(KeeperDraftCardCopy.englishList(["Ming", "Sam"]) == "Ming and Sam")
        #expect(KeeperDraftCardCopy.englishList(["Ming", "Zhou", "Sam"]) == "Ming, Zhou and Sam")
        #expect(KeeperDraftCardCopy.collapsedTitle(starbucks(coffeeZh), lang: "zh-Hans") == "星巴克 £32.00")
    }
}
