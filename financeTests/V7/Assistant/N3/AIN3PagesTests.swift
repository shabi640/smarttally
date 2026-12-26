//
//  AIN3PagesTests.swift
//  financeTests · v7 AI 接口批 · 第二轮 · 单元 N3：稿图 97 进店 · AA · 别人付的、稿图 96 一张欠条（我欠别人）
//
//  进店页模型在三种情况下（我付的 18 / 别人付的 97 / 只知道我的那份 F3-12）的几行字与钮上的字（中英）、掌柜那句；
//  欠条弹层模型在我欠方向下的标题、欠条图、「这次还」三档、单子与钮（中英），掌柜带来的金额落在哪一档；按「还了」写的数。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIN3PagesTests {

    private func model(_ w: U2World, amount: Double, aa: AASplitDraft?, source: String = ReceiptSource.keeper) throws -> ShopPayModel {
        let shop = try w.shop("eat")
        let d = ReceiptDraft(shopID: shop.id, merchant: "Nando's", amount: amount, currencyCode: "GBP",
                             date: MockupFixture.date(2026, 11, 22, 19, 40), stickers: [.aa], source: source, aa: aa,
                             shopName: shop.name)
        let m = ShopPayModel(shopID: shop.id, draft: d)
        m.shop = shop
        return m
    }

    private func rows(_ m: ShopPayModel, _ lang: String) -> [String] {
        m.splitRows(lang: lang).map { "\($0.k)|\($0.v ?? "-")|\($0.byKeeper ? "tag" : "")" }
    }

    // MARK: - 进店页

    @Test func paidByMeLooksExactlyAsBefore() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let m = try model(w, amount: 96, aa: AASplitDraft(total: 96, mine: 24, people: 4))
        #expect(m.otherPaid == false)
        #expect(m.shareOnly == false)
        #expect(rows(m, "zh-Hans") == ["AA|4 人 · 平分 · 我付的|tag", "MINE|我的 £24 · 别人欠我 £72|"])
        #expect(rows(m, "en") == ["AA|4 people · equal · I paid|tag", "MINE|Mine £24 · owed to me £72|"])
        #expect(m.payButtonTitle(lang: "zh-Hans") == "付款 £96 → 吃饭 £24 · 欠条 ×3")
        #expect(m.payButtonTitle(lang: "en") == "Pay £96 → Food £24 · IOU ×3")
        #expect(m.assembledDraft().aa?.payer == nil)
    }

    @Test func someoneElsePaidLooksLike97() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let m = try model(w, amount: 96, aa: .even(total: 96, people: 4, currency: "GBP", payer: "小李"))
        #expect(m.payerIsMe == false)
        #expect(m.payerName == "小李")
        #expect(m.aaOn)
        #expect(m.otherPaid)                              // ⇒ 不印 NOTE（稿图 97 的五行）
        #expect(m.showsLearn == false)
        #expect(m.amount.value == 96)
        #expect(rows(m, "zh-Hans") == ["AA|4 人 · 平分|tag", "PAID|小李付的 · 不是我|tag", "MINE|我的 £24 · 我欠小李 £24|"])
        #expect(rows(m, "en") == ["AA|4 people · equal|tag", "PAID|小李 paid · not me|tag", "MINE|Mine £24 · I owe 小李 £24|"])
        #expect(m.payButtonTitle(lang: "zh-Hans") == "记上 → 吃饭 £24 · 我欠小李 £24")
        #expect(m.payButtonTitle(lang: "en") == "Log → Food £24 · I owe 小李 £24")
        let d = m.assembledDraft()
        #expect(d.aa?.payer == "小李")
        #expect(d.aa?.people == 4)
        #expect(d.aa?.isShareOnly == false)
    }

    @Test func shareOnlyHasAnEmptyAARowAndTheAmountIsMyShare() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let m = try model(w, amount: 24, aa: .shareOnly(mine: 24, payer: "小李"))
        #expect(m.shareOnly)
        #expect(m.aaOn == false)
        #expect(m.otherPaid)
        #expect(m.showsLearn == false)
        #expect(m.amount.value == 24)
        // S3（稿图 115）：多一行空着的 AA（灰字「补上一共多少、几个人（可不写）」）。
        #expect(rows(m, "zh-Hans") == ["PAID|小李付的 · 不是我|tag", "MINE|我欠小李 £24|", "AA|-|"])
        #expect(rows(m, "en") == ["PAID|小李 paid · not me|tag", "MINE|I owe 小李 £24|", "AA|-|"])
        #expect(m.payButtonTitle(lang: "zh-Hans") == "记上 → 吃饭 £24 · 我欠小李 £24")
        #expect(m.payButtonTitle(lang: "en") == "Log → Food £24 · I owe 小李 £24")
        let d = m.assembledDraft()
        #expect(d.aa == .shareOnly(mine: 24, payer: "小李"))
        #expect(d.stickers.contains(.aa))

        // 名字清空：钮暗着。
        m.payerName = " "
        #expect(m.canPay == false)
        #expect(m.payButtonTitle(lang: "zh-Hans") == nil)
        m.payerName = "小李"

        // S3：补一共和人数改在「一共多少、几个人」那一层上办（117 / 118，`AIS3PagesTests`）；这里只钉按下去之后页上的样子。
        m.applySplit(OwedSplitResult(total: 96, people: 4, mine: 24, even: true))
        #expect(m.shareOnly == false)
        #expect(m.aaOn)
        #expect(m.people == 4)
        #expect(m.customMine == nil)
        #expect(m.amount.value == 96)
        #expect(rows(m, "zh-Hans") == ["AA|4 人 · 平分|", "PAID|小李付的 · 不是我|tag", "MINE|我的 £24 · 我欠小李 £24|"])
        #expect(m.assembledDraft().aa == AASplitDraft(total: 96, mine: 24, people: 4, names: [], payer: "小李"))
    }

    @Test func switchingThePayerOnTheManualPageTurnsInto97() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let m = try model(w, amount: 96, aa: AASplitDraft(total: 96, mine: 24, people: 4), source: ReceiptSource.manual)
        m.payerIsMe = false
        #expect(m.canPay == false)                        // 名字还空着
        #expect(rows(m, "zh-Hans") == ["AA|4 人 · 平分|", "PAID|别人付的 · 不是我|", "MINE|我的 £24 · 我欠付钱的人 £24|"])
        m.payerName = "Sam"
        #expect(rows(m, "zh-Hans") == ["AA|4 人 · 平分|", "PAID|Sam付的 · 不是我|", "MINE|我的 £24 · 我欠Sam £24|"])
        #expect(m.payButtonTitle(lang: "zh-Hans") == "记上 → 吃饭 £24 · 我欠Sam £24")
        #expect(m.assembledDraft().aa?.payer == "Sam")
        // 切回我付的：回到 18 的样子。
        m.payerIsMe = true
        #expect(rows(m, "zh-Hans") == ["AA|4 人 · 平分 · 我付的|", "MINE|我的 £24 · 别人欠我 £72|"])
        #expect(m.assembledDraft().aa?.payer == nil)
    }

    @Test func keeperLineFor97AndShareOnly() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let eat = try w.shop("eat")
        let other = ReceiptCopy.draftLine(merchant: "Nando's", amount: 96, currency: "GBP", shop: eat,
                                          aa: .even(total: 96, people: 4, currency: "GBP", payer: "小李"), powerOn: true,
                                          fromShortcut: false, lang: "zh-Hans")
        #expect(other.text == "一共 £96，小李先付了。你的那份 £24 记进吃饭铺；另记 1 张欠条：你欠小李 £24。")
        #expect(other.bold == ["£96", "£24", "你欠小李 £24"])
        let otherEn = ReceiptCopy.draftLine(merchant: "Nando's", amount: 96, currency: "GBP", shop: eat,
                                            aa: .even(total: 96, people: 4, currency: "GBP", payer: "Li"), powerOn: true,
                                            fromShortcut: false, lang: "en")
        #expect(otherEn.text == "Total £96, Li paid first. Your share £24 goes to Food; plus 1 IOU: you owe Li £24.")
        #expect(otherEn.bold == ["£96", "£24", "you owe Li £24"])
        let share = ReceiptCopy.draftLine(merchant: "Nando's", amount: 24, currency: "GBP", shop: eat,
                                          aa: .shareOnly(mine: 24, payer: "小李"), powerOn: true,
                                          fromShortcut: false, lang: "zh-Hans")
        #expect(share.text == "只记你的那份：£24 进吃饭铺；另记 1 张欠条：你欠小李 £24。")   // S3：稿图 115 的那一句
        #expect(share.text.contains("一共") == false)
        let shareEn = ReceiptCopy.draftLine(merchant: "Nando's", amount: 24, currency: "GBP", shop: eat,
                                            aa: .shareOnly(mine: 24, payer: "Li"), powerOn: true,
                                            fromShortcut: false, lang: "en")
        #expect(shareEn.text == "Only your share: £24 goes to Food, plus 1 IOU: you owe Li £24.")
    }

    @Test func payingFromThePageWritesTheDraftShape() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let m = try model(w, amount: 24, aa: .shareOnly(mine: 24, payer: "小李"))
        let p = try ReceiptWriter.pay(m.assembledDraft(), shop: m.shop, learn: m.showsLearn && m.learn,
                                      payerIsMe: m.payerIsMe, payerName: m.payerName, context: w.ctx, now: MockupFixture.now)
        let firstDebt = try #require(p.debtIDs.first)
        let debt = try #require(w.tx(firstDebt))
        #expect(debt.merchant == "小李")
        #expect(Int((debt.amount * 100).rounded()) == -2400)
        #expect(Int(((w.tx(p.receiptID)?.amount ?? 0) * 100).rounded()) == 2400)
    }

    // MARK: - 96 一张欠条（我欠别人）

    @Test func iOweSheetWithoutPrefill() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let row = try #require(IOUEngine.row(MockupFixture.IDs.iouWangBorrowed, context: w.ctx))
        let m = IOUOweSheetModel(row: row, number: 1, now: MockupFixture.now, prefill: nil)
        #expect(m.title(lang: "zh-Hans") == "你欠小王 £300.00")
        #expect(m.title(lang: "en") == "You owe 小王 £300.00")
        #expect(m.sub(lang: "zh-Hans") == "借入 · 11.02 借的 £500 · 11.15 还了 £200 · 22 天了")
        #expect(m.sub(lang: "en") == "Borrowed £500 on 11.02 · repaid £200 on 11.15 · 22 days ago")
        #expect(m.cardAmount == "£300.00")
        #expect(m.cardWhat(lang: "zh-Hans") == "借的 £500 · 还了 £200 · 还剩 £300")
        #expect(m.cardWhat(lang: "en") == "borrowed £500 · repaid £200 · £300 left")
        #expect(IOUOweSheetModel.cardFoot(lang: "zh-Hans") == "自己记着 · 不催")
        #expect(IOUOweSheetModel.cardFoot(lang: "en") == "for my own record")
        #expect(m.cardNo == "No.IOU-0001")
        #expect(m.chips(lang: "zh-Hans").map(\.title) == ["这次还", "全部 £300", "自己填"])
        #expect(m.chips(lang: "en").map(\.title) == ["This time", "all £300", "custom"])
        #expect(m.selectedChip == "all")
        #expect(m.payAmount == 300)
        #expect(m.lines(lang: "zh-Hans").map { "\($0.0)|\($0.1)" } == ["还了之后|打一张小票 · 结清", "算不算花掉|不算 · 不进电力"])
        #expect(m.lines(lang: "en").map { "\($0.0)|\($0.1)" } == ["After paying|a receipt prints · settled", "Spending?|no · not in power"])
        #expect(m.payTitle(lang: "zh-Hans") == "还了 £300")
        #expect(m.payTitle(lang: "en") == "Paid back £300")
        #expect(IOUOweSheetModel.cancelTitle(lang: "zh-Hans") == "取消")
    }

    @Test func iOweSheetWithTheKeepersHundred() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let row = try #require(IOUEngine.row(MockupFixture.IDs.iouWangBorrowed, context: w.ctx))
        var m = IOUOweSheetModel(row: row, number: 1, now: MockupFixture.now, prefill: 100)
        #expect(m.chips(lang: "zh-Hans").map(\.title) == ["这次还", "全部 £300", "£100", "自己填"])
        #expect(m.chips(lang: "en").map(\.title) == ["This time", "all £300", "£100", "custom"])
        #expect(m.selectedChip == "preset")
        #expect(m.payAmount == 100)
        #expect(m.lines(lang: "zh-Hans").first?.1 == "打一张小票 · 还欠小王 £200")
        #expect(m.lines(lang: "en").first?.1 == "a receipt prints · still owe 小王 £200")
        #expect(m.payTitle(lang: "zh-Hans") == "还了 £100")
        #expect(m.payTitle(lang: "en") == "Paid back £100")
        // 点回「全部」。
        m.pick = .all
        #expect(m.payTitle(lang: "zh-Hans") == "还了 £300")
        // 掌柜给的就是还剩的 = 全部；给多了 / 给 0 = 全部（C3 那头已经拒了多的，这里不再出一档）。
        #expect(IOUOweSheetModel(row: row, number: 1, now: MockupFixture.now, prefill: 300).selectedChip == "all")
        #expect(IOUOweSheetModel(row: row, number: 1, now: MockupFixture.now, prefill: 300).preset == nil)
        #expect(IOUOweSheetModel(row: row, number: 1, now: MockupFixture.now, prefill: 400).preset == nil)
        #expect(IOUOweSheetModel(row: row, number: 1, now: MockupFixture.now, prefill: 0).preset == nil)

        // 按「还了 £100」= settle 100：还剩 £200，那张欠条还挂着。
        let pay = IOUOweSheetModel(row: row, number: 1, now: MockupFixture.now, prefill: 100).payAmount
        try IOUEngine.settle(row.iouID, amount: pay, context: w.ctx, now: MockupFixture.now)
        #expect(IOUEngine.row(row.iouID, context: w.ctx)?.amount == 200)
    }

    @Test func iOweSheetForAnAASomeoneElsePaid() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let shop = try w.shop("eat")
        let p = try ReceiptWriter.pay(ReceiptDraft(shopID: shop.id, merchant: "Nando's", amount: 24, currencyCode: "GBP",
                                                   date: MockupFixture.date(2026, 11, 22, 19, 40), stickers: [.aa],
                                                   source: ReceiptSource.keeper, aa: .shareOnly(mine: 24, payer: "小李")),
                                      shop: shop, learn: false, context: w.ctx, now: MockupFixture.now)
        let firstDebt = try #require(p.debtIDs.first)
        let row = try #require(IOUEngine.row(firstDebt, context: w.ctx))
        #expect(row.direction == .iOwe)
        #expect(row.kind == .split)
        let m = IOUOweSheetModel(row: row, number: 7, now: MockupFixture.now, prefill: nil)
        #expect(m.title(lang: "zh-Hans") == "你欠小李 £24.00")
        let note = L("Nando's · AA", "Nando's · split")   // 欠条备注按写下那一刻的语言冻结
        #expect(m.sub(lang: "zh-Hans") == "AA · 11.22 \(note) · 2 天了")
        #expect(m.cardWhat(lang: "zh-Hans") == note)
        #expect(m.chips(lang: "zh-Hans").map(\.title) == ["这次还", "全部 £24", "自己填"])
        #expect(m.payTitle(lang: "zh-Hans") == "还了 £24")
    }

    /// 37（别人欠我）那一张的字一个没动。
    @Test func owedToMeSheetCopyIsUntouched() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let row = try #require(IOUEngine.row(MockupFixture.IDs.iouMing, context: w.ctx))
        #expect(BankCopy.iouTitle(row, lang: "zh-Hans") == "阿明 · 欠你 £24.00")
        #expect(BankCopy.iouTitle(row, lang: "en") == "阿明 · owes you £24.00")
    }
}
