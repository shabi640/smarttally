//
//  AIW2DirectionTests.swift
//  financeTests · v7 AI 接口批第四轮 · 单元 W2：读取工具里钱往哪边走（审查清单 A6）
//
//  ① A6-1：非消费行加 `dir`、金额给正数；同一批命中里两个方向都有时多一格 `by_dir`（「我还别人 200、别人还我 24」不再只剩一个 176）。
//  ② A6-2：`get_receipt` 的 `aa` 块写清谁付的（`paid_by`）、每张欠条谁欠谁（`dir`）和还剩多少（`left`）。
//  ③ A6-3：W2 时 `get_overview.bank` 是街尾招牌那一套（`per_person`，按人轧净额）、计数改名 `open_balances`；
//     W10（RULINGS H3-91）把招牌改成逐张，`get_overview.bank` 跟着换成和 `get_bank` 同一个 `per_iou`、计数叫 `open_ious`（欠条张数）。
//  世界用 B2（`find_receipts` / `get_receipt`）、B1（`show_receipts` 的真出口）、B3 / B4（`get_overview` / `get_bank`）的夹具：
//  稿图数据集（「现在」= 2026-11-24 09:41），本期 11 月里正好有「我还小王 £200」「Sam 还我 £24」两笔还款（清单举的就是这一对）。
//  跑法：`bash scripts/v7/test.sh financeTests/AIW2DirectionTests`
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIW2DirectionTests {

    private func rows(_ value: AssistantJSON) -> [AssistantJSON] { value["rows"]?.arrayValue ?? [] }
    /// `by_dir` 里一个币种、一个方向的合计：`{"GBP": {"in": 24, "out": 200}}`。
    private func split(_ value: AssistantJSON, _ dir: String, cur: String = "GBP") -> Double? {
        value["by_dir"]?[cur]?[dir]?.doubleValue
    }

    // MARK: - ① find_receipts / show_receipts 的行与合计

    /// 清单 A6 的原例：按 `kinds: ["repayment"]` 查本期，合计把「我还别人 200」和「别人还我 24」轧成 176。
    /// 改后：`totals` 照旧是搜索口径的净额（与搜索页同一个数），另给 `by_dir` 两个方向各多少；行的金额是正数、`dir` 说方向。
    @Test func repaymentsThisPeriodKeepBothDirectionsApart() async throws {
        let w = try B2World()
        let value = try #require(await w.call(.findReceipts, ["kinds": ["repayment"], "period": "this_period", "limit": 20]).b2Value)
        #expect(value["count"]?.intValue == 2)
        #expect(value["totals"]?.arrayValue?.first?["total"]?.doubleValue == 176)          // 净额照旧（search_net）
        #expect(split(value, "out") == 200, "我还小王 200：\(value.rendered())")
        #expect(split(value, "in") == 24, "Sam 还我 24：\(value.rendered())")
        let wang = rows(value).first { $0["merchant"]?.stringValue == "小王" }
        let sam = rows(value).first { $0["merchant"]?.stringValue == "Sam" }
        #expect(wang?["amount"]?.doubleValue == 200)
        #expect(wang?["dir"]?.stringValue == "out")
        #expect(sam?["amount"]?.doubleValue == 24)
        #expect(sam?["dir"]?.stringValue == "in")
        #expect(value.renderedCount <= AssistantToolName.findReceipts.maxResultChars)
    }

    /// 每一行的 `dir` 都和库里那张的符号对得上；金额一律正数；普通花销（钱出去的店里小票）不带 `dir`。
    /// 方向的字：in = 钱到了我这儿（进账、退款、借入、别人还我、报销到账、从金库取出）；out = 钱从我这儿出去（借出、我还别人、报销先垫）；
    /// 金库两档是 to_vault / from_vault（存进去 / 取出来）。
    @Test func everyRowSaysWhichWayTheMoneyWent() async throws {
        let w = try B2World()
        var seen: Set<String> = []
        var cursor: String?
        var pages = 0
        repeat {
            var input: AssistantJSON = ["period": "this_period", "limit": 20]
            if let cursor { input = ["cursor": .string(cursor), "limit": 20] }
            let value = try #require(await w.call(.findReceipts, input).b2Value)
            for row in rows(value) {
                let id = try #require(row["id"]?.stringValue)
                guard case .success(let t) = AssistantShortID.receipt(id, ctx: w.ctx()) else { Issue.record("指认不回 \(id)"); continue }
                let amount = try #require(row["amount"]?.doubleValue)
                #expect(amount >= 0, "金额要是正数：\(row.rendered())")
                #expect(abs(amount - abs(MoneyRounding.round(t.amount, to: t.currencyCode))) < 0.005)
                let kind = SearchEngine.kind(of: t)
                let dir = row["dir"]?.stringValue
                let expected: String?
                switch kind {
                case .vault: expected = t.amount < 0 ? "from_vault" : "to_vault"
                case .spend, .bill: expected = t.amount < 0 ? "in" : nil
                default: expected = t.amount < 0 ? "in" : "out"
                }
                #expect(dir == expected, "\(kind.rawValue) \(t.merchant) \(t.amount) → \(row.rendered())")
                if let dir { seen.insert("\(kind.rawValue):\(dir)") }
            }
            cursor = value["cursor"]?.stringValue
            pages += 1
        } while cursor != nil && pages < 20
        // 稿图夹具 11 月里这几种都有：借出（小李 / AA 欠条）、借入（小王）、两个方向的还款、报销先垫（Uber）、金库存取
        for must in ["lent:out", "borrowed:in", "repayment:out", "repayment:in", "claim:out", "vault:to_vault", "vault:from_vault"] {
            #expect(seen.contains(must), "本期应当有 \(must)：\(seen.sorted())")
        }
    }

    /// 进账行：原来是负数（「钱进来」靠符号），改后金额正数 + `dir: in`（`kind: income` 照旧）。
    @Test func incomeRowsArePositiveWithDirIn() async throws {
        let w = try B2World()
        let value = try #require(await w.call(.findReceipts, ["kinds": ["income"], "limit": 20]).b2Value)
        let list = rows(value)
        #expect(list.isEmpty == false)
        #expect(list.allSatisfy { $0["kind"]?.stringValue == "income" && $0["dir"]?.stringValue == "in" && ($0["amount"]?.doubleValue ?? -1) > 0 })
        // 只有进账一个方向：不出 by_dir
        #expect(value["by_dir"] == nil)
    }

    /// 金库：本期存了两笔（£300 + £300 自动存）、取了一笔（£150）—— by_dir 用金库自己的两个字。
    @Test func vaultMovesSplitIntoToAndFromVault() async throws {
        let w = try B2World()
        let value = try #require(await w.call(.findReceipts, ["kinds": ["vault"], "period": "this_period", "limit": 20]).b2Value)
        #expect(split(value, "to_vault") == 600, "\(value.rendered())")
        #expect(split(value, "from_vault") == 150, "\(value.rendered())")
        #expect(value["totals"]?.arrayValue?.first?["total"]?.doubleValue == 450)          // 净额照旧
    }

    /// 普通花销一个方向：没有 by_dir、行里没有 dir（省字：一行约 90 字符）。
    @Test func plainSpendingHasNoDirAndNoSplit() async throws {
        let w = try B2World()
        let value = try #require(await w.call(.findReceipts, ["kinds": ["spend"], "period": "this_period"]).b2Value)
        #expect(value["by_dir"] == nil)
        #expect(rows(value).allSatisfy { $0["dir"] == nil })
    }

    /// show_receipts（真出口、真查询）同样：行是正数 + dir，两个方向都有时给 by_dir。
    @Test func showReceiptsCarriesTheSameSplit() async throws {
        let w = try B1World()
        w.presenter.source = .live
        let value = try #require(await w.call(.showReceipts, ["kinds": ["repayment"], "period": "this_period"]).b1OK)
        #expect(split(value, "out") == 200, "\(value.rendered())")
        #expect(split(value, "in") == 24, "\(value.rendered())")
        #expect(rows(value).allSatisfy { ($0["amount"]?.doubleValue ?? -1) > 0 && $0["dir"] != nil })
        #expect(value.renderedCount <= AssistantToolName.showReceipts.maxResultChars)
    }

    // MARK: - ② get_receipt 的 aa 块

    /// 我付的那张（稿图：Nando's £96 四人平分，阿明 / 小周 / Sam 各欠我 £24，Sam 已经还了）：
    /// `paid_by: me`、`dir: owed_to_me`、人数 4、每张欠条原额 24、还剩多少（Sam 那张还剩 0、结清）。
    @Test func aaIPaidListsWhoOwesMeAndWhatIsLeft() async throws {
        let w = try B2World()
        let value = try #require(await w.call(.getReceipt, ["id": .string(MockupFixture.IDs.aaMine.uuidString)]).b2Value)
        let aa = try #require(value["aa"])
        #expect(aa["paid_by"]?.stringValue == "me", "\(aa.rendered())")
        #expect(aa["dir"]?.stringValue == "owed_to_me")                      // 一张 AA 的欠条同一个方向，写在 AA 这一层
        #expect(aa["people"]?.intValue == 4)
        let debts = aa["debts"]?.arrayValue ?? []
        #expect(debts.count == 3, "\(value.rendered())")
        #expect(debts.allSatisfy { $0["amount"]?.doubleValue == 24 && $0["dir"] == nil }, "\(aa.rendered())")
        let sam = debts.first { $0["who"]?.stringValue == "Sam" }
        #expect(sam?["settled"]?.boolValue == true)
        #expect(sam?["left"]?.doubleValue == 0)
        let ming = debts.first { $0["who"]?.stringValue == "阿明" }
        #expect(ming?["settled"] == nil)                                      // 没结清不写（默认值不出）
        #expect(ming?["left"]?.doubleValue == 24)
        #expect(value.renderedCount <= AssistantToolName.getReceipt.maxResultChars)
    }

    /// 别人付的（只知道我的那份 £24，阿杰付的）：原来回 `{who, amount: -24, settled}`，看不出谁欠谁、还剩多少。
    /// 改后 `paid_by: 阿杰`、`dir: i_owe`、欠条原额 24（正数）、还剩 24；还了 10 之后还剩 14。
    @Test func aaSomeoneElsePaidSaysIOweAndTheRemaining() async throws {
        let w = try B2World()
        let shop = try #require(w.shop("eat"))
        let draft = ReceiptDraft(shopID: shop.id, merchant: "Corner Diner", amount: 24, currencyCode: "GBP", date: w.now,
                                 note: nil, stickers: [.aa], source: ReceiptSource.manual,
                                 aa: .shareOnly(mine: 24, payer: "阿杰"), shopName: shop.name)
        let paid = try ReceiptWriter.pay(draft, shop: shop, learn: false, context: w.context, now: w.now)
        let debtID = try #require(paid.debtIDs.first)

        let before = try #require(await w.call(.getReceipt, ["id": .string(paid.receiptID.uuidString)]).b2Value)
        let aa = try #require(before["aa"])
        #expect(aa["paid_by"]?.stringValue == "阿杰", "\(aa.rendered())")
        #expect(aa["dir"]?.stringValue == "i_owe")
        let debt = try #require(aa["debts"]?.arrayValue?.first)
        #expect(debt["who"]?.stringValue == "阿杰")
        #expect(debt["amount"]?.doubleValue == 24)
        #expect(debt["left"]?.doubleValue == 24)
        #expect(debt["settled"] == nil)

        _ = try IOUEngine.settle(debtID, amount: 10, context: w.context, now: w.now)
        let after = try #require(await w.call(.getReceipt, ["id": .string(paid.receiptID.uuidString)]).b2Value)
        let partly = try #require(after["aa"]?["debts"]?.arrayValue?.first)
        #expect(partly["amount"]?.doubleValue == 24)
        #expect(partly["left"]?.doubleValue == 14, "\(after.rendered())")
        #expect(partly["settled"] == nil)
    }

    /// 别人付的、说了一共和人数（一共 £96 · 4 人 · 阿杰付的）：人数与一共照存的给（`OwedShareFacts`）。
    @Test func aaSomeoneElsePaidWithTotalGivesPeopleAndTotal() async throws {
        let w = try B2World()
        let shop = try #require(w.shop("eat"))
        let draft = ReceiptDraft(shopID: shop.id, merchant: "Corner Diner", amount: 96, currencyCode: "GBP", date: w.now,
                                 note: nil, stickers: [.aa], source: ReceiptSource.manual,
                                 aa: .even(total: 96, people: 4, currency: "GBP", payer: "阿杰"), shopName: shop.name)
        let paid = try ReceiptWriter.pay(draft, shop: shop, learn: false, context: w.context, now: w.now)
        let value = try #require(await w.call(.getReceipt, ["id": .string(paid.receiptID.uuidString)]).b2Value)
        let aa = try #require(value["aa"])
        #expect(aa["paid_by"]?.stringValue == "阿杰")
        #expect(aa["people"]?.intValue == 4, "\(aa.rendered())")
        #expect(aa["total"]?.doubleValue == 96, "\(aa.rendered())")
        #expect(aa["dir"]?.stringValue == "i_owe")
    }

    // MARK: - ③ get_overview.bank 与 get_bank（W10 起都是 per_iou）

    /// 小明欠我 50、我欠小明 30：W10 之前招牌（get_overview）按人轧成「别人欠我 +20」；W10 起和钱庄页（get_bank）一样逐张
    /// 「欠我 +50 · 我欠 +30」，两边同一个口径名 `per_iou`；计数 `open_ious` = 欠条张数（小明两张算 2）。
    @Test func overviewAndGetBankBothCountEachIOU() async throws {
        let w = try B4World()
        defer { w.tearDown() }
        let overviewTool = AssistantToolGetOverview()
        func overviewBank() async throws -> AssistantJSON {
            let registry = AssistantToolRegistry(tools: [overviewTool])
            let v = try #require(await registry.call(name: "get_overview", input: ["sections": ["bank"]], ctx: w.ctx()).b4Value)
            return try #require(v["bank"])
        }
        func summary() async throws -> AssistantJSON {
            try #require(await w.call(.getBank, [:]).b4Value?["summary"])
        }
        let bank0 = try await overviewBank()
        let sum0 = try await summary()
        let buckets0 = w.at { StreetEngine.bank(currency: "GBP", context: w.context) }

        _ = try AIW2ReadFixTests.pinned(w.now) { try IOUEngine.addIOU(.owedToMe, who: "小明", amount: 50, date: w.now, context: w.context, now: w.now) }
        _ = try AIW2ReadFixTests.pinned(w.now) { try IOUEngine.addIOU(.iOwe, who: "小明", amount: 30, date: w.now, context: w.context, now: w.now) }

        let bank1 = try await overviewBank()
        let sum1 = try await summary()
        #expect(bank1["basis"]?.stringValue == "per_iou")
        #expect(abs(bank1["owed_to_me"]!.b4Number - bank0["owed_to_me"]!.b4Number - 50) < 0.005, "逐张：\(bank1.rendered())")
        #expect(abs(bank1["i_owe"]!.b4Number - bank0["i_owe"]!.b4Number - 30) < 0.005)
        #expect(sum1["basis"]?.stringValue == "per_iou")
        let owed0 = sum0["owed_to_me"]?.b4Entry("GBP")?["total"]?.b4Number ?? .nan
        let owed1 = sum1["owed_to_me"]?.b4Entry("GBP")?["total"]?.b4Number ?? .nan
        let owe0 = sum0["i_owe"]?.b4Entry("GBP")?["total"]?.b4Number ?? .nan
        let owe1 = sum1["i_owe"]?.b4Entry("GBP")?["total"]?.b4Number ?? .nan
        #expect(abs(owed1 - owed0 - 50) < 0.005)
        #expect(abs(owe1 - owe0 - 30) < 0.005)
        // 计数：欠条张数（与设置页「N 张欠条」同一个数），小明两张算 2；iou_count / open_balances 两个旧名都不在了。
        let buckets1 = w.at { StreetEngine.bank(currency: "GBP", context: w.context) }
        #expect(bank1["iou_count"] == nil, "\(bank1.rendered())")
        #expect(bank1["open_balances"] == nil, "\(bank1.rendered())")
        #expect(bank1["open_ious"]?.intValue == buckets1.iouCount)
        #expect(buckets1.iouCount == buckets0.iouCount + 2)
        #expect((sum1["owed_to_me"]?.b4Entry("GBP")?["n"]?.intValue ?? 0) - (sum0["owed_to_me"]?.b4Entry("GBP")?["n"]?.intValue ?? 0) == 1)
        #expect((sum1["i_owe"]?.b4Entry("GBP")?["n"]?.intValue ?? 0) - (sum0["i_owe"]?.b4Entry("GBP")?["n"]?.intValue ?? 0) == 1)
    }

    /// 两个工具的说明讲同一个口径：get_overview 说钱庄那一块和 get_bank 一样逐张、谁欠谁去 get_bank；get_bank 说逐张、两个方向不相抵。
    @Test func descriptionsExplainBothIOUBases() throws {
        let overview = try #require(AIW2Catalog.tool("get_overview")?["description"]?.stringValue)
        #expect(overview.contains("per_iou"))
        #expect(overview.contains("never netted"))
        #expect(overview.contains("get_bank"))
        #expect(overview.contains("open_ious"))
        let bank = try #require(AIW2Catalog.tool("get_bank")?["description"]?.stringValue)
        #expect(bank.contains("per_iou"))
        #expect(bank.contains("never netted"))
    }
}

/// 工具定义（`Resources/AssistantTools.json`，运行时原样发给模型的那一份）里查一个工具 / 一个参数的说明。
@MainActor
enum AIW2Catalog {
    static func tool(_ name: String) -> AssistantJSON? {
        AssistantToolCatalog.definitions?.arrayValue?.first { $0["name"]?.stringValue == name }
    }

    static func param(_ tool: String, _ name: String) -> AssistantJSON? {
        self.tool(tool)?["input_schema"]?["properties"]?[name]
    }

    static func paramText(_ tool: String, _ name: String) -> String {
        param(tool, name)?["description"]?.stringValue ?? ""
    }

    static func text(_ tool: String) -> String {
        self.tool(tool)?["description"]?.stringValue ?? ""
    }
}
