//
//  AIW10BankPerIOUTests.swift
//  financeTests · v7 AI 接口批第四轮 · 单元 W10：钱庄的数改成逐张（RULINGS H3-91）
//
//  街尾钱庄招牌、小组件、设置页「N 张欠条」、掌柜事实 `KeeperFacts.bank`、`get_overview.bank` 全部和钱庄页黑块同一个数：
//  `IOUEngine.summary`（逐张、两个方向不相抵、张数 = 欠条张数，等报销的垫付算进「别人欠我」—— 钱庄页就这么算）。
//  改前招牌那一套按「人 × 币种」轧净（`IOULedger.buckets`）：小明欠我 50、我欠小明 30 ⇒ 招牌「欠我 £20」，张数算 1。
//  世界：稿图数据集（「现在」= 2026-11-24 09:41；别人欠我 £286 · 4 张、我欠别人 £300 · 1 张）上再记三张：
//  借给小明 50、问小明借了 30（同一个人两个方向）、再借给阿明 10（阿明已经有一张 AA 欠条 £24：同一个人同一个方向两张）。
//  跑法：`bash scripts/v7/test.sh financeTests/AIW10BankPerIOUTests`
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIW10BankPerIOUTests {

    /// 夹具 + 三张：小明 +50（欠我）、小明 −30（我欠）、阿明 +10（欠我，第二张）。
    private func world() throws -> B4World {
        let w = try B4World()
        _ = try AIW2ReadFixTests.pinned(w.now) { try IOUEngine.addIOU(.owedToMe, who: "小明", amount: 50, date: w.now, context: w.context, now: w.now) }
        _ = try AIW2ReadFixTests.pinned(w.now) { try IOUEngine.addIOU(.iOwe, who: "小明", amount: 30, date: w.now, context: w.context, now: w.now) }
        _ = try AIW2ReadFixTests.pinned(w.now) { try IOUEngine.addIOU(.owedToMe, who: "阿明", amount: 10, date: w.now, context: w.context, now: w.now) }
        return w
    }

    private func cents(_ v: Double) -> Int { Int((v * 100).rounded()) }

    // MARK: - 引擎：招牌 / 设置 / get_overview 读的 StreetEngine.bank

    /// 钱庄页黑块（`IOUEngine.summary`）：别人欠我 286 + 50 + 10 = £346 · 6 张；我欠别人 300 + 30 = £330 · 2 张。
    /// 招牌那一份必须是同一组数（改前：欠我 £316 = 286 + 轧过的小明 20 + 阿明 10，张数 4 + 1；我欠 £300 · 1；合计 6 张）。
    @Test func streetBankIsTheBankPageNumbers() throws {
        let w = try world()
        defer { w.tearDown() }
        let page = w.at { IOUEngine.summary(currency: "GBP", context: w.context, now: w.now) }
        #expect(cents(page.owedToMe) == 34_600)
        #expect(page.owedCount == 6)
        #expect(cents(page.iOwe) == 33_000)
        #expect(page.iOweCount == 2)

        let sign = w.at { StreetEngine.bank(currency: "GBP", context: w.context) }
        #expect(cents(sign.owedToMe) == cents(page.owedToMe), "欠我：招牌 \(sign.owedToMe) ≠ 钱庄页 \(page.owedToMe)")
        #expect(sign.owedToMeCount == page.owedCount, "欠我张数：招牌 \(sign.owedToMeCount) ≠ 钱庄页 \(page.owedCount)")
        #expect(cents(sign.iOwe) == cents(page.iOwe), "我欠：招牌 \(sign.iOwe) ≠ 钱庄页 \(page.iOwe)")
        #expect(sign.iOweCount == page.iOweCount, "我欠张数：招牌 \(sign.iOweCount) ≠ 钱庄页 \(page.iOweCount)")
        #expect(sign.iouCount == 8, "两个方向的欠条张数相加：\(sign.iouCount)")

        // 多币种不相加：日元街一张欠条都没有，英镑那几张不串过去。
        let yen = w.at { StreetEngine.bank(currency: "JPY", context: w.context) }
        #expect(yen.owedToMe == 0 && yen.iOwe == 0 && yen.iouCount == 0)
    }

    // MARK: - 掌柜事实 + 小组件快照

    /// `KeeperFacts.bank`（掌柜那几句、小组件快照都读它）同一组数；小组件快照里 iouCount − owedCount 就是我欠那一侧的张数。
    @Test func keeperFactsAndWidgetSnapshotAreTheBankPageNumbers() throws {
        let w = try world()
        defer { w.tearDown() }
        let page = w.at { IOUEngine.summary(currency: "GBP", context: w.context, now: w.now) }
        let facts = w.at { KeeperFacts.bank(currency: "GBP", now: w.now, context: w.context) }
        #expect(cents(facts.owedToMe) == cents(page.owedToMe), "掌柜事实欠我 \(facts.owedToMe) ≠ 钱庄页 \(page.owedToMe)")
        #expect(facts.owedCount == page.owedCount)
        #expect(cents(facts.iOwe) == cents(page.iOwe), "掌柜事实我欠 \(facts.iOwe) ≠ 钱庄页 \(page.iOwe)")
        #expect(facts.iouCount == page.owedCount + page.iOweCount)

        let snap = w.at {
            StreetWidgetSnapshotWriter.snapshot(context: w.context, now: w.now, lang: "zh-Hans", home: "GBP", billingDay: 1)
        }
        #expect(cents(snap.bank.owed) == 34_600)
        #expect(snap.bank.owedCount == 6)
        #expect(cents(snap.bank.iOwe) == 33_000)
        #expect(snap.bank.iouCount == 8)
        #expect(snap.bank.iOweCount == 2)
        #expect(StreetWidgetCopy.iouLines(snap) == [["6 张欠条 · 我欠 £330"], ["6 张欠条", "我欠 £330"]])
    }

    // MARK: - 设置页

    /// 16b「金库 £2,150 · N 张欠条」：N = 两个方向的欠条张数（改前数的是人 × 币种的账加报销：6）。
    @Test func settingsCountsIOUs() throws {
        let w = try world()
        defer { w.tearDown() }
        let s = w.at { SettingsSummary.make(SettingsFacts.collect(context: w.context, lang: "zh-Hans", bundle: U7World.about), lang: "zh-Hans") }
        #expect(s.bankSmall == "工资 20 号自动进 · 金库 £2,150 · 8 张欠条；都不算花掉、不进电力")
    }

    // MARK: - get_overview.bank

    /// 口径名换成和 `get_bank` 一样的 `per_iou`；`open_balances`（人 × 币种的账）换成 `open_ious`（欠条张数）。
    @Test func overviewBankIsPerIOU() async throws {
        let w = try world()
        defer { w.tearDown() }
        let registry = AssistantToolRegistry(tools: [AssistantToolGetOverview()])
        let value = try #require(await registry.call(name: "get_overview", input: ["sections": ["bank"]], ctx: w.ctx()).b4Value)
        #expect(value["bank"]?.rendered() == #"{"basis":"per_iou","i_owe":330,"income_period":3404.2,"open_ious":8,"owed_to_me":346,"vault_total":2150}"#)

        // 和 get_bank 的摘要逐格对得上（同一个函数）。
        let summary = try #require(await w.call(.getBank, [:]).b4Value?["summary"])
        let bank = try #require(value["bank"])
        #expect(summary["basis"]?.stringValue == bank["basis"]?.stringValue)
        #expect(summary["owed_to_me"]?.b4Entry("GBP")?["total"]?.b4Number == bank["owed_to_me"]?.b4Number)
        #expect(summary["i_owe"]?.b4Entry("GBP")?["total"]?.b4Number == bank["i_owe"]?.b4Number)
        let n = (summary["owed_to_me"]?.b4Entry("GBP")?["n"]?.intValue ?? -1) + (summary["i_owe"]?.b4Entry("GBP")?["n"]?.intValue ?? -1)
        #expect(bank["open_ious"]?.intValue == n)
    }

    /// 工具说明跟着换：不再说按人轧净、不再有 open_balances；写明逐张、两个方向不相抵、张数是欠条张数、报销算在欠我里。
    @Test func overviewDescriptionSaysPerIOU() throws {
        let overview = try #require(AIW2Catalog.tool("get_overview")?["description"]?.stringValue)
        #expect(overview.contains("per_iou"))
        #expect(overview.contains("never netted"))
        #expect(overview.contains("open_ious"))
        #expect(!overview.contains("per_person"))
        #expect(!overview.contains("open_balances"))
        #expect(!overview.contains("nets each person"))
    }

    // MARK: - 街尾招牌的三种写法（UI-SPEC §3.23「钱庄的数逐张算」）

    private func summary(owed: Double, owedN: Int, owe: Double, oweN: Int, vault: Double = 2150, income: Double = 3404.2) -> StreetEngine.BankSummary {
        StreetEngine.BankSummary(currencyCode: "GBP", income: income, incomeCount: 3, vault: vault,
                                 owedToMe: owed, owedToMeCount: owedN, iOwe: owe, iOweCount: oweN)
    }

    /// 有人欠我 →「欠我 £286」（我欠的不减）；没人欠我、只有我欠别人 →「我欠 £300」；两样都没有 →「没有欠条」。
    @Test(arguments: ["zh-Hans", "en"])
    func streetSignThreeStates(lang: String) {
        let en = lang == "en"
        let both = StreetHomeModel.bankModel(summary(owed: 286, owedN: 4, owe: 300, oweN: 1), currency: "GBP", lang: lang)
        #expect(both.left == (en ? "Owed £286" : "欠我 £286"))
        let oweOnly = StreetHomeModel.bankModel(summary(owed: 0, owedN: 0, owe: 300, oweN: 1), currency: "GBP", lang: lang)
        #expect(oweOnly.left == (en ? "I owe £300" : "我欠 £300"))
        let none = StreetHomeModel.bankModel(summary(owed: 0, owedN: 0, owe: 0, oweN: 0), currency: "GBP", lang: lang)
        #expect(none.left == (en ? "no IOUs" : "没有欠条"))
        // 什么都没有（没进账、没金库、没欠条）：照旧是暗的那块「£0 · 没有欠条」，左下不再重复一遍。
        let empty = StreetHomeModel.bankModel(summary(owed: 0, owedN: 0, owe: 0, oweN: 0, vault: 0, income: 0), currency: "GBP", lang: lang)
        #expect(empty.times == (en ? "no IOUs" : "没有欠条"))
        #expect(empty.left == nil)
    }

    /// 招牌读的就是引擎那一份：同一个人两个方向（小明 +50 / −30）不再轧成 +20。
    @Test func streetSignReadsTheEngine() throws {
        let w = try world()
        defer { w.tearDown() }
        let sign = w.at { StreetHomeModel.bankModel(StreetEngine.bank(currency: "GBP", context: w.context), currency: "GBP", lang: "zh-Hans") }
        #expect(sign.left == "欠我 £346")
    }

    // MARK: - 小组件「欠我」那一格（70 屏；没人欠我时稿图没画，照招牌的三种状态推）

    @Test func widgetIOUCounterThreeStates() {
        var s = StreetWidgetSample.screen69()      // 欠我 £286 · 4 张 · 我欠 £300（5 张）
        var c = StreetWidgetCopy.iouCounter(s)
        #expect(c.label == "欠我")
        #expect(c.amount == "£286")
        #expect(c.lines == [["4 张欠条 · 我欠 £300"], ["4 张欠条", "我欠 £300"]])

        s.bank.owed = 0
        s.bank.owedCount = 0
        s.bank.iouCount = 1
        c = StreetWidgetCopy.iouCounter(s)
        #expect(c.label == "我欠")
        #expect(c.amount == "£300")
        #expect(c.lines == [["1 张欠条"]])

        s.bank.iOwe = 0
        s.bank.iouCount = 0
        c = StreetWidgetCopy.iouCounter(s)
        #expect(c.label == "欠我")
        #expect(c.amount == "£0")
        #expect(c.lines == [["没有欠条"]])

        var en = StreetWidgetSample.screen69(lang: "en")
        en.bank.owed = 0
        en.bank.owedCount = 0
        en.bank.iouCount = 1
        c = StreetWidgetCopy.iouCounter(en)
        #expect(c.label == "I OWE")
        #expect(c.lines == [["1 IOU"]])
    }
}
