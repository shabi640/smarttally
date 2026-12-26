//
//  AIS5WhoPaidTests.swift
//  financeTests · v7 第三轮 · 单元 S5：「谁付的」那一列，欠条都结清了的人也列（RULINGS F9-65）
//
//  116（还没记上）/ 120（记上之后）的 `WhoPaidSheetModel.knownPeople`：还挂着欠条的人在前（按最早那张欠条的先后，小字照旧），
//  欠条都结清了的人排在后面、「我」「别人」前面，小字「以前有过欠条 · 都结清了」；名字按现有的归一写法只出现一次；
//  选了结清的那位 = 换到那个人名下（单子、钮同别的人）。夹具里结清的是 Sam（11.22 那顿 AA 的一份，当天还清）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIS5WhoPaidTests {

    private let when = MockupFixture.date(2026, 11, 22, 19, 40)

    /// 只知道我的那份：店里 £24 + 一张我欠 `payer` £24 的欠条。
    private func shareOnly(_ w: U2World, payer: String) throws -> ReceiptWriter.Payment {
        let shop = try w.shop("eat")
        let d = ReceiptDraft(shopID: shop.id, merchant: "Nando's", amount: 24, currencyCode: "GBP", date: when,
                             note: "和同事", stickers: [.aa], source: ReceiptSource.manual, aa: .shareOnly(mine: 24, payer: payer),
                             shopName: shop.name)
        return try ReceiptWriter.pay(d, shop: shop, learn: false, context: w.ctx, now: when)
    }

    /// 单子的行（值里夹粗体的 `**` 记号去掉再比）。
    private func kv(_ lines: [(String, String)]) -> [String] { lines.map { "\($0.0)|\(STReceiptKV.plain($0.1))" } }

    @Test func peopleWithOnlySettledIOUsAreListedLast() throws {
        let w = try U2World(power: true)
        defer { w.tearDown() }
        // 夹具：小王（我欠 £300）、小李（欠我 £200）、阿明 / 小周（各欠我 £24）还挂着；Sam 那张 11.22 还清了。
        let known = WhoPaidSheetModel.knownPeople(context: w.ctx, lang: "zh-Hans")
        #expect(known.map(\.name) == ["小王", "小李", "阿明", "小周", "Sam"])
        #expect(known.last?.sub == "以前有过欠条 · 都结清了")
        #expect(known.last?.icon == "people")
        #expect(WhoPaidSheetModel.knownPeople(context: w.ctx, lang: "en").last?.sub == "had IOUs before · all settled")
        #expect(known.first?.sub == "你已经欠小王 1 张 £300 · 逐张算，不合并")              // 挂着的那几行一个字不变

        // 116（还没记上）：现在这位 · 挂着的 · 结清了的 · 我 · 别人。
        let shop = try w.shop("eat")
        let d = ReceiptDraft(shopID: shop.id, amount: 24, currencyCode: "GBP", date: when, stickers: [.aa], source: ReceiptSource.keeper,
                             aa: .shareOnly(mine: 24, payer: "小李"), shopName: shop.name)
        let page = ShopPayModel(shopID: shop.id, draft: d)
        page.shop = shop
        let sheet = page.whoPaidModel(known: known, powerOn: true)
        #expect(sheet.persons("zh-Hans").map(\.name) == ["小李", "小王", "阿明", "小周", "Sam", "我", "别人"])
        let sam = WhoPaidSheetModel.personID("Sam")
        #expect(sheet.choice(selected: sam, newName: "") == .other("Sam"))
        #expect(kv(sheet.slip(selected: sam, newName: "", lang: "zh-Hans")).first == "欠条|我欠小李 £24 → 我欠Sam £24")
        #expect(sheet.confirm(selected: sam, newName: "", lang: "zh-Hans") == ("Sam付的", true))

        // 120（记上之后）：同样的次序；现在这位是 Sam 时只出现一次（名字按现有的归一写法比）。
        let p = try shareOnly(w, payer: "sam")
        let share = try #require(IOUEngine.owedShare(of: p.receiptID, context: w.ctx))
        let logged = WhoPaidSheetModel.knownPeople(excluding: share.debt.id, context: w.ctx, lang: "zh-Hans")
        #expect(logged.map(\.name) == ["小王", "小李", "阿明", "小周"])               // Sam 现在挂着这一张（正在改的）：不算结清，也不重复列
        let who = WhoPaidSheetModel(stage: .logged, payer: share.payer, mine: share.owed, currency: "GBP", people: nil, total: nil,
                                    shop: share.receipt.category, powerOn: true, day: "11.22", repaid: 0, known: logged)
        #expect(who.persons("zh-Hans").map(\.name) == ["sam", "小王", "小李", "阿明", "小周", "我", "别人"])
        // 换到小王之后，Sam 又只剩那张结清的：回到「结清了」那一段。
        try IOUEngine.changePayer(of: p.receiptID, to: .other("小王"), context: w.ctx)
        let after = WhoPaidSheetModel.knownPeople(excluding: share.debt.id, context: w.ctx, lang: "zh-Hans")
        #expect(after.map(\.name) == ["小王", "小李", "阿明", "小周", "Sam"])
    }

    /// 141（RULINGS F10-73，用户选「照稿图列三位」）：欠条还过钱、换不了人 ⇒ 只列现在这位 + 名单最前面的两位（次序同 120），
    /// 结清的人、「我」「别人」都不列；名单不足两位就有几位列几位。能换人的 116 / 120 / 142 一行不变。
    @Test func whenThePayerCannotChangeOnlyThreeRowsAreListed() throws {
        let w = try U2World(power: true)
        defer { w.tearDown() }
        let known = WhoPaidSheetModel.knownPeople(context: w.ctx, lang: "zh-Hans")                 // 小王 / 小李 / 阿明 / 小周 / Sam（结清）
        #expect(known.map(\.allSettled) == [false, false, false, false, true])
        func sheet(_ repaid: Double, settled: Bool = false, _ list: [WhoPaidSheetModel.Person]) -> WhoPaidSheetModel {
            WhoPaidSheetModel(stage: .logged, payer: "小李", mine: 24, currency: "GBP", people: 4, total: 96, shop: "Food",
                              powerOn: true, day: "11.22", repaid: repaid, known: list, settled: settled)
        }
        // 还过一部分 / 还清了：三行，现在这位亮在最前面。
        #expect(sheet(10, known).persons("zh-Hans").map(\.name) == ["小李", "小王", "阿明"])
        #expect(sheet(10, known).persons("zh-Hans").first?.sub == "现在这位 · 欠条挂在小李名下 · 还了 £10")
        #expect(sheet(24, settled: true, known).persons("en").map(\.name) == ["小李", "小王", "阿明"])
        // 名单不足两位：有几位列几位；结清的人不算数。
        #expect(sheet(10, Array(known.prefix(2))).persons("zh-Hans").map(\.name) == ["小李", "小王"])
        #expect(sheet(10, known.filter { $0.name == "小李" || $0.allSettled }).persons("zh-Hans").map(\.name) == ["小李"])
        #expect(sheet(10, []).persons("zh-Hans").map(\.name) == ["小李"])
        // 能换人的照旧整列：120（没还过）7 行。
        #expect(sheet(0, known).persons("zh-Hans").map(\.name) == ["小李", "小王", "阿明", "小周", "Sam", "我", "别人"])
        // 116 / 142（还没记上，草稿上的人；142 写了一共）：7 行。
        for people in [nil, 4] as [Int?] {
            let draft = WhoPaidSheetModel(stage: .draft, payer: "小李", mine: 24, currency: "GBP", people: people, total: people.map { _ in 96.0 },
                                          shop: "Food", powerOn: true, day: "11.22", repaid: 0, known: known)
            #expect(draft.persons("zh-Hans").count == 7)
        }
    }
}
