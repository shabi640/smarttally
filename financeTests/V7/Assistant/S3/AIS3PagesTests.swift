//
//  AIS3PagesTests.swift
//  financeTests · v7 第三轮 · 单元 S3：别人付的那一面的页与小票（稿图 113–121，UI-SPEC §3.20）
//
//  进店页 115 的几行与掌柜那句；「谁付的」那一层（116 还没记上 / 120 记上之后）的一列人、单子、钮；
//  「一共多少、几个人」那一层（117 对得上 / 118 对不上的两种结果 / 121 记上之后）的贴纸、单子、钮；
//  两层按下去页上的草稿变成什么（PAID 选「我」的两种结果、补上之后变成 97）；
//  113 两段的小票与底下那行（有 / 没有「一共」）；119 多出来的三行；114 草稿卡的页眉。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIS3PagesTests {

    private let when = MockupFixture.date(2026, 11, 22, 19, 40)

    private func page(_ w: U2World, amount: Double, aa: AASplitDraft?, merchant: String? = "Nando's") throws -> ShopPayModel {
        let shop = try w.shop("eat")
        let d = ReceiptDraft(shopID: shop.id, merchant: merchant, amount: amount, currencyCode: "GBP", date: when,
                             stickers: [.aa], source: ReceiptSource.keeper, aa: aa, shopName: shop.name)
        let m = ShopPayModel(shopID: shop.id, draft: d)
        m.shop = shop
        return m
    }

    private func rows(_ m: ShopPayModel, _ lang: String) -> [String] {
        m.splitRows(lang: lang).map { "\($0.k)|\($0.v ?? "(" + ($0.placeholder ?? "") + ")")|\($0.byKeeper ? "tag" : "")" }
    }

    private func logged(_ w: U2World, shareOnly: Bool = false, payer: String = "小李") throws -> ReceiptWriter.Payment {
        let shop = try w.shop("eat")
        let aa: AASplitDraft = shareOnly ? .shareOnly(mine: 24, payer: payer) : .even(total: 96, people: 4, currency: "GBP", payer: payer)
        let d = ReceiptDraft(shopID: shop.id, merchant: "Nando's", amount: shareOnly ? 24 : 96, currencyCode: "GBP", date: when,
                             note: "和同事", stickers: [.aa], source: ReceiptSource.manual, aa: aa, shopName: shop.name)
        return try ReceiptWriter.pay(d, shop: shop, learn: false, context: w.ctx, now: when)
    }

    /// 单子的行（值里夹粗体的 `**` 记号去掉再比；哪几段是粗体另钉）。
    private func kv(_ lines: [(String, String)]) -> [String] { lines.map { "\($0.0)|\(STReceiptKV.plain($0.1))" } }

    // MARK: - 115 进店页

    @Test func shareOnlyPageLooksLike115() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let m = try page(w, amount: 24, aa: .shareOnly(mine: 24, payer: "小李"), merchant: nil)
        #expect(m.shareOnly)
        #expect(m.otherPaid)
        #expect(rows(m, "zh-Hans") == ["PAID|小李付的 · 不是我|tag", "MINE|我欠小李 £24|", "AA|(补上一共多少、几个人（可不写）)|"])
        #expect(rows(m, "en") == ["PAID|小李 paid · not me|tag", "MINE|I owe 小李 £24|", "AA|(Add total and head count (optional))|"])
        #expect(m.payButtonTitle(lang: "zh-Hans") == "记上 → 吃饭 £24 · 我欠小李 £24")
        let eat = try w.shop("eat")
        let line = ReceiptCopy.draftLine(merchant: nil, amount: 24, currency: "GBP", shop: eat, aa: .shareOnly(mine: 24, payer: "小李"),
                                         powerOn: true, fromShortcut: false, lang: "zh-Hans")
        #expect(line.text == "只记你的那份：£24 进吃饭铺；另记 1 张欠条：你欠小李 £24。")
        #expect(line.bold == ["£24", "你欠小李 £24"])
        let en = ReceiptCopy.draftLine(merchant: nil, amount: 24, currency: "GBP", shop: eat, aa: .shareOnly(mine: 24, payer: "Li"),
                                       powerOn: true, fromShortcut: false, lang: "en")
        #expect(en.text == "Only your share: £24 goes to Food, plus 1 IOU: you owe Li £24.")
        #expect(en.bold == ["£24", "you owe Li £24"])
    }

    // MARK: - 116 谁付的（还没记上）

    @Test func whoPaidOnThePage() throws {
        let w = try U2World(power: true)
        defer { w.tearDown() }
        let m = try page(w, amount: 24, aa: .shareOnly(mine: 24, payer: "小李"), merchant: nil)
        let known = WhoPaidSheetModel.knownPeople(context: w.ctx, lang: "zh-Hans")
        // 欠条里出现过、现在还挂着的人，按最早那张欠条的先后；S5（RULINGS F9-65）起，都结清了的 Sam 也列，排在后面。
        #expect(known.map(\.name) == ["小王", "小李", "阿明", "小周", "Sam"])
        #expect(known.first?.sub == "你已经欠小王 1 张 £300 · 逐张算，不合并")
        #expect(known[3].sub == "小周欠你 1 张 £24 · 两边不相抵")
        #expect(known[4].sub == "以前有过欠条 · 都结清了")
        #expect(WhoPaidSheetModel.knownPeople(context: w.ctx, lang: "en").first?.sub == "you already owe 小王 1 IOU of £300 · kept separate")

        let sheet = m.whoPaidModel(known: known, powerOn: true)
        #expect(sheet.title("zh-Hans") == "谁付的？")
        #expect(sheet.sub("zh-Hans") == "现在：小李付的 · 你欠小李 £24 · 换了人，欠条跟着换到那个人名下")
        #expect(sheet.sub("en") == "Now: 小李 paid · you owe 小李 £24 · change the person and the IOU moves to them")
        let persons = sheet.persons("zh-Hans")
        #expect(persons.map(\.name) == ["小李", "小王", "阿明", "小周", "Sam", "我", "别人"])
        #expect(persons.map(\.icon) == ["people", "people", "people", "people", "people", "wallet", "plus"])
        #expect(persons[0].sub == "现在这位 · 草稿上写的")
        #expect(persons[5].sub == "我付的 · 就是一张普通的小票 £24，不记欠条")
        #expect(persons[6].sub == "写一个新名字")
        #expect(sheet.persons("en")[5].sub == "I paid · then it's a plain £24 receipt, no IOU")

        let wang = WhoPaidSheetModel.personID("小王")
        #expect(sheet.choice(selected: wang, newName: "") == .other("小王"))
        #expect(kv(sheet.slip(selected: wang, newName: "", lang: "zh-Hans"))
                == ["欠条|我欠小李 £24 → 我欠小王 £24", "吃饭铺|£24 · 不变", "电力|扣 £24 · 不变"])
        #expect(kv(sheet.slip(selected: wang, newName: "", lang: "en"))
                == ["IOU|I owe 小李 £24 → I owe 小王 £24", "Food shop|£24 · unchanged", "Power|takes £24 · unchanged"])
        #expect(sheet.slip(selected: wang, newName: "", lang: "zh-Hans").first?.1 == "我欠小李 £24 → **我欠小王 £24**")   // 稿图加粗的那一段
        #expect(sheet.confirm(selected: wang, newName: "", lang: "zh-Hans") == ("小王付的", true))
        // 现在这位：没变，钮暗着。
        let li = WhoPaidSheetModel.personID("小李")
        #expect(sheet.choice(selected: li, newName: "") == nil)
        #expect(sheet.slip(selected: li, newName: "", lang: "zh-Hans").first?.1 == "我欠小李 £24 · 不变")
        #expect(sheet.confirm(selected: li, newName: "", lang: "zh-Hans") == ("小李付的", false))
        // 我 / 别人。
        #expect(sheet.choice(selected: WhoPaidSheetModel.meID, newName: "") == .me)
        #expect(sheet.slip(selected: WhoPaidSheetModel.meID, newName: "", lang: "zh-Hans").first?.1 == "我欠小李 £24 → 不记欠条")
        #expect(sheet.confirm(selected: WhoPaidSheetModel.meID, newName: "", lang: "zh-Hans") == ("我付的", true))
        #expect(sheet.confirm(selected: WhoPaidSheetModel.newID, newName: " ", lang: "zh-Hans") == ("先写名字", false))
        #expect(sheet.choice(selected: WhoPaidSheetModel.newID, newName: " 老陈 ") == .other("老陈"))
        #expect(sheet.confirm(selected: WhoPaidSheetModel.newID, newName: "老陈", lang: "zh-Hans") == ("老陈付的", true))
    }

    @Test func pickingThePayerOnThePage() throws {
        let w = try U2World()
        defer { w.tearDown() }
        // 换成别人：欠条记到那个人名下，别的不变；「掌柜填的」不再贴在 PAID 上。
        let m = try page(w, amount: 24, aa: .shareOnly(mine: 24, payer: "小李"), merchant: nil)
        m.openWhoPaid()
        #expect(m.sheet == .whoPaid)
        m.applyPayer(.other("小王"))
        #expect(m.sheet == nil)
        #expect(rows(m, "zh-Hans") == ["PAID|小王付的 · 不是我|", "MINE|我欠小王 £24|", "AA|(补上一共多少、几个人（可不写）)|"])
        #expect(m.assembledDraft().aa == .shareOnly(mine: 24, payer: "小王"))

        // 选「我」、没写一共：变回一张普通的小票，PAID / MINE 收起来，钮变回「付款」。
        m.applyPayer(.me)
        #expect(m.shareOnly == false)
        #expect(m.aaOn == false)
        #expect(m.otherPaid == false)
        #expect(rows(m, "zh-Hans").isEmpty)
        #expect(m.payButtonTitle(lang: "zh-Hans") == "付款 £24.00 → 吃饭")
        #expect(m.assembledDraft().aa == nil)
        #expect(m.assembledDraft().stickers.contains(.aa) == false)

        // 选「我」、写了一共：变成 18（我付的 AA）。
        let full = try page(w, amount: 96, aa: .even(total: 96, people: 4, currency: "GBP", payer: "小李"))
        let sheet = full.whoPaidModel(known: [], powerOn: false)
        // 新稿 142（97 上点 PAID）：「我付的 · 变成我付的 AA，另外三份是别人欠我」；单子用「会记」的口气。
        #expect(sheet.meSub("zh-Hans") == "我付的 · 变成我付的 AA，另外三份是别人欠我")
        #expect(sheet.meSub("en") == "I paid · becomes my split; the other three owe me")
        #expect(sheet.slip(selected: WhoPaidSheetModel.meID, newName: "", lang: "zh-Hans").first?.0 == "欠条会记")
        #expect(sheet.slip(selected: WhoPaidSheetModel.meID, newName: "", lang: "zh-Hans").first?.1 == "我欠小李 £24 → 别人欠我 3 张 £72")
        full.applyPayer(.me)
        #expect(rows(full, "zh-Hans") == ["AA|4 人 · 平分 · 我付的|tag", "MINE|我的 £24 · 别人欠我 £72|"])
        #expect(full.payButtonTitle(lang: "zh-Hans") == "付款 £96 → 吃饭 £24 · 欠条 ×3")
        #expect(full.assembledDraft().aa?.payer == nil)
    }

    /// 一条总规矩：在进店页上按的，打一张全屏小票（`router.overlay == .printed`）；别人付的这种另记下刚才那份草稿（113「撤销」→ 回到这一页）。
    @Test func payingOnThePagePrintsTheReceipt() throws {
        let w = try U2World()
        defer { w.tearDown() }
        ShopPayModel.lastOwedPayment = nil
        let router = AppRouter()
        let m = try page(w, amount: 24, aa: .shareOnly(mine: 24, payer: "小李"), merchant: nil)
        router.push(.shopPay(shopID: m.shop?.id, draft: m.draft))
        m.pay(context: w.ctx, router: router)
        let last = try #require(ShopPayModel.lastOwedPayment)
        #expect(router.overlay == .printed(receiptID: last.receiptID))      // 打小票
        #expect(router.path.isEmpty)                                        // 进店页已经退掉：按「好」底下就是来的那一页
        #expect(last.draft.aa == .shareOnly(mine: 24, payer: "小李"))
        #expect(last.shopID == m.shop?.id)
        #expect(IOUEngine.owedShare(of: last.receiptID, context: w.ctx)?.payer == "小李")
        // 我付的 AA 不记（19 的「撤销」照旧只收起）。
        let mine = try page(w, amount: 96, aa: AASplitDraft(total: 96, mine: 24, people: 4))
        mine.pay(context: w.ctx, router: router)
        #expect(ShopPayModel.lastOwedPayment == nil)
        if case .printed? = router.overlay {} else { Issue.record("我付的 AA 也应打小票") }
    }

    // MARK: - 117 / 118 一共多少、几个人（还没记上）

    @Test func addingTheTotalWhenItMatches() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let m = try page(w, amount: 24, aa: .shareOnly(mine: 24, payer: "小李"), merchant: nil)
        var s = try #require(m.splitModel(powerOn: true))
        #expect(s.hadFacts == false)
        #expect(s.title("zh-Hans") == "一共多少、几个人？")
        #expect(s.sub("zh-Hans") == "可以不写 · 现在只记了你的那份 £24")
        #expect(s.boxLabel(editingMine: false, lang: "zh-Hans") == "一共 · £ GBP")
        #expect(s.people == 2)
        #expect(kv(s.slip("zh-Hans")) == ["我的那份|先填一共多少"])
        #expect(s.confirm("zh-Hans").enabled == false)
        #expect(s.cancelTitle("zh-Hans") == "不写了")

        s.total = 96
        s.people = 4
        #expect(s.mismatch == false)
        #expect(s.keepChips("zh-Hans") == nil)
        #expect(s.peopleChips("zh-Hans").items.map(\.title) == ["几个人", "2", "3", "4", "5", "6", "更多"])
        #expect(s.peopleChips("zh-Hans").selected == "n4")
        #expect(s.splitChips("zh-Hans").items.map(\.title) == ["怎么分", "平分", "我的那份自己填"])
        #expect(kv(s.slip("zh-Hans")) == ["我的那份|£96 ÷ 4 = £24.00 · 和你说的一样", "店里记|£24 · 不变", "欠条|我欠小李 £24 · 不变",
                                          "小票上多印|一共 £96 · 4 人"])
        #expect(kv(s.slip("en")) == ["My share|£96 ÷ 4 = £24.00 · same as you said", "In the shop|£24 · unchanged",
                                     "IOU|I owe 小李 £24 · unchanged", "Extra receipt line|£96 in all · 4 people"])
        #expect(s.slip("zh-Hans").first?.1 == "£96 ÷ 4 = **£24.00** · 和你说的一样")
        #expect(s.confirm("zh-Hans") == ("补上 · £96 · 4 人", true))
        #expect(s.confirm("en") == ("Add · £96 · 4 people", true))
        #expect(s.result == OwedSplitResult(total: 96, people: 4, mine: 24, even: true))

        // 补上之后页面变成 97 的样子（金额 96，多出 AA 那一行）。
        m.applySplit(try #require(s.result))
        #expect(m.shareOnly == false)
        #expect(m.aaOn)
        #expect(m.amount.value == 96)
        #expect(rows(m, "zh-Hans") == ["AA|4 人 · 平分|", "PAID|小李付的 · 不是我|tag", "MINE|我的 £24 · 我欠小李 £24|"])
        #expect(m.assembledDraft().aa == AASplitDraft(total: 96, mine: 24, people: 4, names: [], payer: "小李"))
        // 97 上再点 AA：同一层，一共和人数是填好的，这回是「改」。
        let again = try #require(m.splitModel(powerOn: false))
        #expect(again.hadFacts)
        #expect(again.total == 96)
        #expect(again.people == 4)
        #expect(again.title("zh-Hans") == "怎么分的？")
        #expect(again.sub("zh-Hans") == "现在：一共 £96 · 4 人平分 · 我的那份 £24")
        #expect(again.confirm("zh-Hans") == ("改成 4 人 · 我的 £24", false))            // 没变：暗着
        #expect(again.cancelTitle("zh-Hans") == "取消")
    }

    @Test func addingTheTotalWhenItDoesNotMatch() throws {
        let w = try U2World()
        defer { w.tearDown() }
        let m = try page(w, amount: 24, aa: .shareOnly(mine: 24, payer: "小李"), merchant: nil)
        var s = try #require(m.splitModel(powerOn: true))
        s.total = 100
        s.people = 4
        #expect(s.mismatch)
        let keep = try #require(s.keepChips("zh-Hans"))
        #expect(keep.items.map(\.title) == ["对不上 · 用哪个", "£24 · 我说的", "£25 · 平分"])
        #expect(keep.items.first?.kind == .warnLabel)
        #expect(keep.selected == "said")                                               // 默认留我说的
        #expect(try #require(s.keepChips("en")).items.map(\.title) == ["Mismatch · pick", "£24 · mine", "£25 · even"])
        // 单子把两种结果都印出来。
        #expect(kv(s.slip("zh-Hans")) == ["平分算出来|£100 ÷ 4 = £25.00 · 你说的是 £24", "留我说的 £24|店里记 £24 · 欠条 £24 · 都不变",
                                          "改成平分 £25|店里记 £24 → £25 · 欠条 £24 → £25", "小票上多印|一共 £100 · 4 人"])
        #expect(kv(s.slip("en")) == ["Even split gives|£100 ÷ 4 = £25.00 · you said £24", "Keep my £24|Shop £24 · IOU £24 · unchanged",
                                     "Switch to even £25|Shop £24 → £25 · IOU £24 → £25", "Extra receipt line|£100 in all · 4 people"])
        // 钮上写着留的是哪个数。
        #expect(s.confirm("zh-Hans") == ("补上 · 我的那份 £24", true))
        #expect(s.result == OwedSplitResult(total: 100, people: 4, mine: 24, even: false))
        s.keep = .even
        #expect(s.confirm("zh-Hans") == ("补上 · 我的那份 £25", true))
        #expect(s.result == OwedSplitResult(total: 100, people: 4, mine: 25, even: true))

        // 留我说的 → 页上是自定的我那份。
        s.keep = .said
        m.applySplit(try #require(s.result))
        #expect(rows(m, "zh-Hans") == ["AA|4 人 · 自定|", "PAID|小李付的 · 不是我|tag", "MINE|我的 £24 · 我欠小李 £24|"])
        #expect(m.assembledDraft().aa == AASplitDraft(total: 100, mine: 24, people: 4, names: [], payer: "小李"))

        // 一共比我的那份还少：分不开，钮暗着。
        var bad = try #require(try page(w, amount: 24, aa: .shareOnly(mine: 24, payer: "小李")).splitModel(powerOn: false))
        bad.total = 20
        bad.keep = .said
        #expect(bad.result == nil)
        #expect(bad.confirm("zh-Hans").enabled == false)
        // 过了 6 个人：多一颗选中的数。
        bad.people = 8
        #expect(bad.peopleChips("zh-Hans").items.map(\.title) == ["几个人", "2", "3", "4", "5", "6", "8", "更多"])
    }

    // MARK: - 113 两段的小票

    @Test func printedReceiptHasTwoParts() throws {
        let w = try U2World(power: true)
        defer { w.tearDown() }
        let p = try logged(w)
        let tx = try #require(w.tx(p.receiptID))
        let m = PrintedReceiptModel(tx: tx, context: w.ctx, lang: "zh-Hans")
        #expect(m.rows.map(\.n) == ["Nando's", "欠条 ×1"])
        #expect(m.rows.map(\.tag) == ["我的那份", "钱庄"])
        #expect(m.rows.map(\.dir) == [nil, .iOwe])
        #expect(m.rows.map(\.s) == ["吃饭 · 和同事 · 一共 £96，小李付的", "我欠小李 · 还没还"])
        #expect(m.rows.map(\.amount) == ["24.00", "24.00"])
        #expect(m.rows.map(\.kind) == [.normal, .normal])                               // 欠条那行不是绿色的「+」
        #expect(m.total.0 == "LOGGED · 钱还没出去")                                      // 不印 PAID
        #expect(m.total.1 == "£24.00")                                                  // 两行不相加
        #expect(m.meta.map { "\($0.0)|\($0.1)" } == ["吃饭铺本月 +£24 · 电力扣这个|钱庄 · 我欠别人 +£24"])
        #expect(m.extra.map { "\($0.0)|\($0.1)" } == ["两行是同一笔 £24，不相加|还小李时不再算花掉"])
        #expect(m.owedDebtID == p.debtIDs.first)
        #expect(m.gain == "+2 章")                                                      // 记了一张 + 写了一句；欠条不另给章

        let en = PrintedReceiptModel(tx: tx, context: w.ctx, lang: "en")
        #expect(en.rows.map(\.s) == ["Food · 和同事 · £96 in all · 小李 paid", "I owe 小李 · not repaid yet"])
        #expect(en.rows.map(\.tag) == ["My share", "Bank"])
        #expect(en.total.0 == "LOGGED · NOT PAID")
        #expect(en.meta.map { "\($0.0)|\($0.1)" } == ["Food +£24 · off power|Bank · I owe +£24"])
        #expect(en.extra.map { "\($0.0)|\($0.1)" } == ["Same £24 twice: don't add|Repaying 小李 isn't spending"])

        // 没写一共：不印「一共 £96，」那半句。
        let s = try logged(w, shareOnly: true)
        let only = PrintedReceiptModel(tx: try #require(w.tx(s.receiptID)), context: w.ctx, lang: "zh-Hans")
        #expect(only.rows.map(\.s) == ["吃饭 · 和同事 · 小李付的", "我欠小李 · 还没还"])
        #expect(only.total.0 == "LOGGED · 钱还没出去")

        // 我付的（19）照旧三段、PAID。
        let mine = PrintedReceiptModel(tx: try #require(w.tx(MockupFixture.IDs.aaMine)), context: w.ctx, lang: "zh-Hans")
        #expect(mine.rows.count == 3)
        #expect(mine.total.0 == "PAID")
        #expect(mine.owedDebtID == nil)
    }

    // MARK: - 119–121 记上之后

    @Test func receiptPageRowsAndSheets() throws {
        let w = try U2World(power: true)
        defer { w.tearDown() }
        let p = try logged(w)
        let share = try #require(IOUEngine.owedShare(of: p.receiptID, context: w.ctx))
        #expect(OwedReceiptCopy.amountRow(share, lang: "zh-Hans") == "£24.00 · 我的那份")
        #expect(OwedReceiptCopy.aaRow(share, lang: "zh-Hans") == "4 人 · 平分 · 一共 £96")
        #expect(OwedReceiptCopy.iouRow(share, lang: "zh-Hans") == "我欠小李 £24 · 还没还")
        #expect(OwedReceiptCopy.aaRow(share, lang: "en") == "4 people · even · £96 in all")
        #expect(OwedReceiptCopy.iouRow(share, lang: "en") == "I owe 小李 £24 · not repaid")
        let line = OwedReceiptCopy.keeperLine(share, lang: "zh-Hans")
        #expect(line.text == "记了两样：吃饭铺 £24 和欠条我欠小李 £24。换人、改 AA、撤销、删除，都是两样一起。")          // 新稿 119
        #expect(line.bold == ["£24", "我欠小李 £24"])
        let face = OwedShareReceiptFace(share: share, context: w.ctx, lang: "zh-Hans")
        #expect(face.pageMetaLeft == "GBP · 线下 · AA 4 人")
        #expect(face.rows.map(\.id) == [OwedShareReceiptFace.mineRowID, OwedShareReceiptFace.iouRowID])

        // 120 谁付的（记上之后）。
        let known = WhoPaidSheetModel.knownPeople(excluding: share.debt.id, context: w.ctx, lang: "zh-Hans")
        // 小李原来就欠我 £200（另一张），正在改的那张不算；结清了的 Sam 排在最后（S5 · F9-65）。
        #expect(known.map(\.name) == ["小王", "小李", "阿明", "小周", "Sam"])
        let who = WhoPaidSheetModel(stage: .logged, payer: share.payer, mine: share.owed, currency: "GBP", people: 4, total: 96,
                                    shop: share.receipt.category, powerOn: true, day: "11.22", repaid: 0, known: known)
        #expect(who.sub("zh-Hans") == "已经记上了：小李付的 · 你欠小李 £24 · 这张欠条还没还过")
        #expect(who.persons("zh-Hans").map(\.name) == ["小李", "小王", "阿明", "小周", "Sam", "我", "别人"])
        #expect(who.persons("zh-Hans")[0].sub == "现在这位 · 欠条挂在小李名下")
        #expect(who.persons("zh-Hans")[5].sub == "我付的 · 欠条删掉，另外三份变成别人欠我")
        #expect(who.persons("en")[5].sub == "I paid · the IOU goes; the other three owe me")
        let wang = WhoPaidSheetModel.personID("小王")
        #expect(kv(who.slip(selected: wang, newName: "", lang: "zh-Hans"))
                == ["欠条|我欠小李 £24 → 我欠小王 £24", "吃饭铺 · 账本 11.22 · 电力|都不变", "回执|多一条「换了谁付的」· 能撤销"])
        #expect(kv(who.slip(selected: wang, newName: "", lang: "en"))
                == ["IOU|I owe 小李 £24 → I owe 小王 £24", "Food · ledger 11.22 · power|unchanged",
                    "History|new entry \"payer changed\" · can be undone"])
        #expect(who.confirm(selected: wang, newName: "", lang: "zh-Hans") == ("小王付的", true))
        // 还过一部分的：单子上直说，钮暗着。
        let repaid = WhoPaidSheetModel(stage: .logged, payer: "小李", mine: 24, currency: "GBP", people: 4, total: 96,
                                       shop: share.receipt.category, powerOn: true, day: "11.22", repaid: 10, known: known)
        // 新稿 141：副标题说还了多少、还剩多少；不印单子，一张橙边纸条；钮「去那张欠条」（→ 96）。
        #expect(repaid.sub("zh-Hans") == "已经记上了：小李付的 · 这张欠条还了 £10 · 还剩 £14")
        #expect(repaid.slip(selected: wang, newName: "", lang: "zh-Hans").isEmpty)
        #expect(repaid.blockNote("zh-Hans")?.text == "已经还给小李 £10。要换付钱的人，先去欠条上撤销那次还款，再回来换。")
        #expect(repaid.persons("zh-Hans").first?.sub == "现在这位 · 欠条挂在小李名下 · 还了 £10")
        #expect(repaid.confirm(selected: wang, newName: "", lang: "zh-Hans") == ("去那张欠条", true))

        // 121 怎么分的（记上之后）：4 个人改成 3 个人。
        var split = OwedReceiptSheets.splitModel(share, sheet: .splitPreset(people: 3), powerOn: true, day: "11.22")
        #expect(split.title("zh-Hans") == "怎么分的？")
        #expect(split.sub("zh-Hans") == "已经记上了：一共 £96 · 4 人平分 · 我的那份 £24")
        #expect(split.sub("en") == "Logged: £96 in all · 4 people, even · mine £24")
        #expect(kv(split.slip("zh-Hans")) == ["我的那份|£96 ÷ 3 = £32.00 · 原来 £24", "吃饭铺这张|£24 → £32 · 账本 11.22 那格、电力跟着变",
                                              "欠条|我欠小李 £24 → £32", "章和回执|章不动 · 回执里能撤销"])
        #expect(kv(split.slip("en")) == ["My share|£96 ÷ 3 = £32.00 · was £24", "The Food receipt|£24 → £32 · ledger 11.22 & power too",
                                         "IOU|I owe 小李 £24 → £32", "Stamps & history|stamps stay · undo in History"])
        #expect(split.slip("zh-Hans").map(\.1).prefix(3) == ["£96 ÷ 3 = **£32.00** · 原来 £24", "£24 → **£32** · 账本 11.22 那格、电力跟着变",
                                                           "我欠小李 £24 → **£32**"])
        #expect(split.confirm("zh-Hans") == ("改成 3 人 · 我的 £32", true))
        #expect(split.confirm("en") == ("3 people · mine £32", true))
        #expect(split.cancelTitle("zh-Hans") == "取消")
        #expect(split.keepChips("zh-Hans") == nil)                                       // 改的时候没有「我说的」
        split.people = 4
        #expect(split.unchanged)
        #expect(split.confirm("zh-Hans").enabled == false)
        // 按下去：真的改成 3 个人。
        split.people = 3
        let r = try #require(split.result)
        try IOUEngine.changeSplit(of: p.receiptID, total: try #require(r.total), people: r.people, mine: r.even ? nil : r.mine, context: w.ctx)
        let after = try #require(IOUEngine.owedShare(of: p.receiptID, context: w.ctx))
        #expect(OwedReceiptCopy.amountRow(after, lang: "zh-Hans") == "£32.00 · 我的那份")
        #expect(OwedReceiptCopy.aaRow(after, lang: "zh-Hans") == "3 人 · 平分 · 一共 £96")
        #expect(OwedReceiptCopy.iouRow(after, lang: "zh-Hans") == "我欠小李 £32 · 还没还")

        // 没写一共的那种：AA 那行空着，那一层是「补」。
        let s = try logged(w, shareOnly: true, payer: "小周")
        let only = try #require(IOUEngine.owedShare(of: s.receiptID, context: w.ctx))
        #expect(OwedReceiptCopy.aaRow(only, lang: "zh-Hans") == nil)
        #expect(OwedShareReceiptFace(share: only, context: w.ctx, lang: "zh-Hans").pageMetaLeft == "GBP · 线下 · AA")
        let add = OwedReceiptSheets.splitModel(only, powerOn: true, day: "11.22")
        #expect(add.hadFacts == false)
        #expect(add.title("zh-Hans") == "一共多少、几个人？")
        #expect(add.total == nil)
        // 还过一部分之后：欠条那一行、底下那行跟着说实话。
        // S5 · RULINGS F9-64：改钱数不再一律拦 —— 新的数（平分 £25）不小于已还 £10 就让改、单子上说还剩怎么变；比已还的小才拦住。
        try IOUEngine.settle(only.debt.id, amount: 10, context: w.ctx)
        let paid = try #require(IOUEngine.owedShare(of: s.receiptID, context: w.ctx))
        #expect(OwedReceiptCopy.iouRow(paid, lang: "zh-Hans") == "我欠小周 · 还了 £10 · 剩 £14")                     // 新稿 138
        #expect(OwedShareReceiptFace(share: paid, context: w.ctx, lang: "zh-Hans").total.0 == "LOGGED")
        var partly = OwedReceiptSheets.splitModel(paid, powerOn: true, day: "11.22")
        partly.total = 100
        partly.people = 4
        partly.keep = .even
        #expect(partly.blocked == false)
        #expect(partly.confirm("zh-Hans") == ("补上 · 我的那份 £25", true))
        #expect(partly.slip("zh-Hans").last?.1 == "已经还过 £10 · 还剩 £14 → **£15**")
        partly.keep = .said
        #expect(partly.blocked == false)
        #expect(partly.confirm("zh-Hans") == ("补上 · 我的那份 £24", true))
        partly.split = .custom
        partly.customMine = 8
        #expect(partly.blocked)
        #expect(partly.confirm("zh-Hans") == ("先把数对上", false))                                      // 新稿 140
        #expect(kv(partly.slip("zh-Hans")) == ["现在记的|店里 £24 · 欠条 £24 · 还了 £10 · 都没动"])
    }

    // MARK: - 114 草稿卡

    @Test func shareOnlyDraftCardHeadMatches114() throws {
        let shop = KeeperDraftCardShop(id: UUID(), name: "吃饭", label: "吃饭铺", icon: "dining")
        let now = MockupFixture.date(2026, 11, 24, 20, 10)
        let draft = ReceiptDraft(shopID: shop.id, amount: 24, currencyCode: "GBP", date: now, stickers: [.aa],
                                 aa: .shareOnly(mine: 24, payer: "小李"))
        let face = KeeperDraftCardCopy.face(draft: draft, shop: shop, learnRule: nil, candidates: [], powerOn: true, now: now, lang: "zh-Hans")
        #expect(face.headRight == "小李付的 · 钱还没出去")
        #expect(face.amount == "£24.00")
        #expect(face.amountCap == "我的那份")                                            // 不印「一共」和「几人」
        #expect(face.lines == [.init(label: "时间", value: "今天 20:10")])
        #expect(face.debt?.cap == "小李先付了。£24 记进吃饭铺，电力只扣这个；1 张欠条挂在钱庄「我欠别人」。")
        #expect(face.payTitle == "记上 £24")
        let en = KeeperDraftCardCopy.face(draft: draft, shop: KeeperDraftCardShop(id: shop.id, name: "Food", label: "Food shop", icon: "dining"),
                                          learnRule: nil, candidates: [], powerOn: true, now: now, lang: "en")
        #expect(en.headRight == "小李 paid · nothing paid yet")
    }
}
