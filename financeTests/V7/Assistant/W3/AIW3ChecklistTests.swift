//
//  AIW3ChecklistTests.swift
//  financeTests · v7 AI 接口批 · 第四轮 W3：写入工具（Windows 评测会话审查清单 A4、D1–D8、C3 里写入的部分）
//
//  每条先写成在没改的代码上会红的测试（W0 第 1 条：清单是别人的结论，先复现再改；红测那一趟 total=25 failed=15，见 W3-NOTES ③），再配一条「正常用法照过」。
//  这一份只用改之前就有的接口，所以能在没改的代码上编过、跑出红；要新接口才能写的（合并页取槽、去处条再填一次、
//  工资自动存的预估）在 `AIW3NewBehaviorTests.swift`。
//  内存库 + 稿图数据集（2026-11-24 周二 09:41；开街 2026-08-01）；工具调用一律走生产的工具数组拼成的注册表（门挂在数组上，
//  直接 new 出来的工具不过门），除非那一条要测的就是工具自己。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@MainActor
enum AIW3 {
    /// 生产里的写入工具数组（`AssistantToolRegistry.standard()` 拼的就是它们）。
    static var writeTools: [any AssistantTool] {
        AssistantWriteToolsReceipt.tools + AssistantWriteToolsChat.tools + AssistantWriteToolsPages.tools
    }

    static func registry() -> AssistantToolRegistry { AssistantToolRegistry(tools: writeTools) }

    /// 走注册表调一次（这一轮单开，调完看它摆了什么）。
    static func call(_ w: AIC1World, _ name: AssistantToolName, _ input: AssistantJSON, said: String = "x")
        async -> (result: AssistantToolResult, turn: KeeperChatTurn) {
        let turn = w.chat.begin(said: said, at: w.clock.now, scrollsIntoView: false)
        let result = await registry().call(name: name.rawValue, input: input, ctx: w.ctx(said, turn: turn))
        return (result, turn)
    }

    /// 生成好的工具定义里某个工具（`Resources/AssistantTools.json`）。
    static func definition(_ name: String) -> AssistantJSON? {
        AssistantToolCatalog.definitions?.arrayValue?.first { $0["name"]?.stringValue == name }
    }

    static func paramDescription(_ tool: String, _ param: String) -> String {
        definition(tool)?["input_schema"]?["properties"]?[param]?["description"]?.stringValue ?? ""
    }

    static func toolDescription(_ tool: String) -> String { definition(tool)?["description"]?.stringValue ?? "" }

    /// 12 个归 W3 的写入工具各一份合法的 `dry_run` 入参（夹具里的名字；`propose_undo` 归 W4，不在这里）。
    static func validDryRuns(_ w: AIC1World) throws -> [(AssistantToolName, AssistantJSON)] {
        let plain = try w.plainReceipt()
        return [
            (.proposeReceipt, ["amount": 4.5, "merchant": "W3 Cafe", "shop": "Coffee", "dry_run": true]),
            (.proposeReceiptEdit, ["id": .string(plain.id.uuidString), "set": ["note": "W3 note"], "dry_run": true]),
            (.proposeBulkEdit, ["action": "move_shop", "to_shop": "Food", "merchant": "Tesco", "dry_run": true]),
            (.proposeBudget, ["scope": "power", "amount": 1640, "dry_run": true]),
            (.proposeRule, ["action": "set", "merchant": "W3 Mart", "shop": "Grocery", "dry_run": true]),
            (.proposeSetting, ["key": "billing_day", "value": .number(StreetSettings.billingDay == 15 ? 16 : 15), "dry_run": true]),
            (.proposeDayClose, ["date": "2026-11-23", "dry_run": true]),
            (.proposeBill, ["action": "add", "name": "W3 Gym", "amount": 30, "dry_run": true]),
            (.proposeIOU, ["action": "settle", "person": "小李", "amount": 50, "dry_run": true]),
            (.proposeShop, ["action": "create", "name": "W3宠物", "dry_run": true]),
            (.proposeVault, ["action": "add_goal", "name": "W3 Trip", "target": 500, "dry_run": true]),
            (.proposeWarranty, ["action": "add", "name": "W3 Kettle", "dry_run": true]),
        ]
    }

    static func with(_ input: AssistantJSON, _ key: String, _ value: AssistantJSON) -> AssistantJSON {
        var o = input.objectValue ?? [:]
        o[key] = value
        return .object(o)
    }
}

@Suite(.v7Serial) @MainActor
struct AIW3ChecklistTests {

    // MARK: - D1 写入工具也拦定义之外的参数

    /// 清单 D1：13 个写入工具不拦定义之外的参数（`AssistantReadGate` 只包了读取、展示、帮助）。W3 管其中 12 个（`propose_undo` 归 W4）。
    /// 走注册表：多一个定义里没有的键 ⇒ `invalid`、说出是哪个键；什么都不摆、不登记、库一个字节不变。
    @Test func writeToolsRefuseKeysOutsideTheirDefinition() async throws {
        try await AIC2Settings.keep {
            let w = try AIC1World()
            let before = w.fullDigest()
            let cases = try AIW3.validDryRuns(w)
            #expect(cases.count == 12)
            for (name, input) in cases {
                let (result, turn) = await AIW3.call(w, name, AIW3.with(input, "zz_extra", 1))
                let message = result.error?.message ?? ""
                if result.error?.code != .invalid || !message.contains("zz_extra") {
                    Issue.record("\(name.rawValue) 收下了定义外的键：\(result.json.rendered())")
                }
                #expect(turn.blocks.isEmpty, "\(name.rawValue)")
            }
            #expect(w.previews.pendingIDs.isEmpty)
            #expect(w.fullDigest() == before)
        }
    }

    /// D1 的落点：嵌套对象（`aa`、`set`）里多出来的键同样拦 —— `aa.payer` 被静默丢掉时，「小李付的」会被当成「我付的」，
    /// 卡上印出三张别人欠我的欠条（拒绝变写入的那一族）。
    @Test func nestedKeysOutsideTheDefinitionAreRefusedToo() async throws {
        let w = try AIC1World()
        let before = w.ledgerDigest()
        let plain = try w.plainReceipt()
        let probes: [(AssistantToolName, AssistantJSON, String)] = [
            (.proposeReceipt, ["amount": 96, "merchant": "W3 Nandos", "shop": "Food", "aa": ["people": 4, "payer": "小李"], "dry_run": true], "payer"),
            (.proposeReceiptEdit, ["id": .string(plain.id.uuidString), "set": ["amount": 5, "colour": "red"], "dry_run": true], "colour"),
        ]
        for (name, input, key) in probes {
            let (result, turn) = await AIW3.call(w, name, input)
            let message = result.error?.message ?? ""
            if result.error?.code != .invalid || !message.contains(key) {
                Issue.record("\(name.rawValue) 收下了嵌套的 \(key)：\(result.json.rendered())")
            }
            #expect(turn.blocks.isEmpty)
        }
        #expect(w.ledgerDigest() == before)
    }

    /// 正常用法照过：12 份合法入参走注册表都照常回 `dry_run`（门不误拦）。
    @Test func validInputsStillPassTheGate() async throws {
        try await AIC2Settings.keep {
            let w = try AIC1World()
            for (name, input) in try AIW3.validDryRuns(w) {
                let (result, _) = await AIW3.call(w, name, input)
                let value = result.value
                if value?["dry_run"]?.boolValue != true {
                    Issue.record("\(name.rawValue) 合法的 dry_run 被拒：\(result.json.rendered())")
                }
            }
        }
    }

    /// 正常用法照过：工具自己专门答的几种「定义外的说法」照旧走到工具、拿到那句带指路的话（不被门换成一句泛泛的 invalid）。
    @Test func keysTheToolsAnswerThemselvesStillReachThem() async throws {
        let w = try AIC1World()
        let plain = try w.plainReceipt()
        let currency = await AIW3.call(w, .proposeReceiptEdit, ["id": .string(plain.id.uuidString), "set": ["currency": "EUR"]])
        #expect(currency.result.error?.code == .unsupported)
        #expect(currency.result.error?.message == AssistantWriteToolsReceiptCopy.currencyUnsupported("zh-Hans"))
        let weekly = await AIW3.call(w, .proposeBill, ["action": "add", "name": "W3 Gym", "frequency": "weekly"])
        #expect(weekly.result.error?.code == .unsupported)
        #expect(weekly.result.error?.message == AssistantWriteToolsPagesCopy.monthlyOnly("zh-Hans"))
        let deleteShop = await AIW3.call(w, .proposeShop, ["action": "delete", "shop": "Coffee"])
        #expect(deleteShop.result.error?.code == .unsupported)
        let topUp = await AIW3.call(w, .proposeReceipt, ["amount": 50, "entry": "top_up"])
        #expect(topUp.result.error?.code == .unsupported)
    }

    // MARK: - D2 金额按币种的最小单位取整，取整后是 0 的拒

    /// 清单 D2：0.004 会得到一张「£0.00」的小票；12.345 不取整就存。
    @Test(arguments: [
        #"{"amount": 0.004, "merchant": "W3 Tiny", "shop": "Coffee", "dry_run": true}"#,
        #"{"amount": 0.4, "currency": "JPY", "merchant": "W3 Tiny", "shop": "Food", "dry_run": true}"#,
    ])
    func receiptAmountsThatRoundToZeroAreRefused(_ text: String) async throws {
        let w = try AIC1World()
        let before = w.ledgerDigest()
        let (result, turn) = await AIW3.call(w, .proposeReceipt, try AssistantJSON.parse(text))
        #expect(result.error?.code == .invalid, "\(text) → \(result.json.rendered())")
        #expect(turn.blocks.isEmpty)
        #expect(w.ledgerDigest() == before)
    }

    /// 12.345 这一格是红测之后补的（清单原文的例子；改前同样原样回 12.345）：它的二进制略大于 12.345，×100 正好落在 1234.5，
    /// `MoneyRounding` 就近离零 ⇒ 12.35。
    @Test(arguments: [
        (#"{"amount": 12.346, "merchant": "W3 Round", "shop": "Coffee", "dry_run": true}"#, 12.35),
        (#"{"amount": 12.344, "merchant": "W3 Round", "shop": "Coffee", "dry_run": true}"#, 12.34),
        (#"{"amount": 12.345, "merchant": "W3 Round", "shop": "Coffee", "dry_run": true}"#, 12.35),
        (#"{"amount": 1200.4, "currency": "JPY", "merchant": "W3 Ramen", "shop": "Food", "dry_run": true}"#, 1200),
    ])
    func receiptAmountsAreRoundedToTheCurrencysMinorUnit(_ text: String, _ expected: Double) async throws {
        let w = try AIC1World()
        let (result, _) = await AIW3.call(w, .proposeReceipt, try AssistantJSON.parse(text))
        let value = try #require(result.value, "\(text) → \(result.json.rendered())")
        #expect(value["receipt"]?["amount"]?.doubleValue == expected, "\(text) → \(value.rendered())")
    }

    /// 草稿卡上那张（不是 dry_run）也是取整后的数：按「付款」写下去的就是卡上印的。
    @Test func theDraftCardCarriesTheRoundedAmount() async throws {
        let w = try AIC1World()
        let (task, turn) = await w.start(ProposeReceiptTool(), ["amount": 12.346, "merchant": "W3 Round", "shop": "Coffee"], said: "W3 Round 12.346")
        let card = try #require(AIC1World.draftCard(turn))
        #expect(card.draft.amount == 12.35)
        w.previews.decline(card.previewID)
        _ = await task.value
    }

    /// 改金额、电力、欠条、账单、新店额度、金库目标：同一条规矩（取整后是 0 ⇒ invalid，什么都不摆）。
    @Test func otherWriteAmountsThatRoundToZeroAreRefused() async throws {
        let w = try AIC1World()
        let before = w.ledgerDigest()
        let plain = try w.plainReceipt()
        let probes: [(AssistantToolName, AssistantJSON)] = [
            (.proposeReceiptEdit, ["id": .string(plain.id.uuidString), "set": ["amount": 0.004], "dry_run": true]),
            (.proposeBudget, ["scope": "power", "amount": 0.004, "dry_run": true]),
            (.proposeBudget, ["scope": "shop_limit", "shop": "Coffee", "amount": 0.004, "dry_run": true]),
            (.proposeIOU, ["action": "settle", "person": "小李", "amount": 0.004, "dry_run": true]),
            (.proposeBill, ["action": "add", "name": "W3 Gym", "amount": 0.004, "dry_run": true]),
            (.proposeShop, ["action": "create", "name": "W3宠物", "limit": 0.004, "dry_run": true]),
            (.proposeVault, ["action": "add_goal", "name": "W3 Trip", "target": 0.004, "dry_run": true]),
        ]
        for (name, input) in probes {
            let (result, turn) = await AIW3.call(w, name, input)
            if result.error?.code != .invalid { Issue.record("\(name.rawValue) 收下了取整后为 0 的金额：\(result.json.rendered())") }
            #expect(turn.blocks.isEmpty, "\(name.rawValue)")
        }
        #expect(w.ledgerDigest() == before)
    }

    /// 正常用法照过：一分钱、整数、日元整数都照收。
    @Test func ordinaryAmountsStillPass() async throws {
        let w = try AIC1World()
        for text in [#"{"amount": 0.01, "merchant": "W3 Penny", "shop": "Coffee", "dry_run": true}"#,
                     #"{"amount": 4.5, "merchant": "W3 Cafe", "shop": "Coffee", "dry_run": true}"#,
                     #"{"amount": 1200, "currency": "JPY", "merchant": "W3 Ramen", "shop": "Food", "dry_run": true}"#] {
            let (result, _) = await AIW3.call(w, .proposeReceipt, try AssistantJSON.parse(text))
            #expect(result.value?["dry_run"]?.boolValue == true, "\(text) → \(result.json.rendered())")
        }
    }

    // MARK: - D3 收摊的日子

    /// 清单 D3：`propose_day_close` 接受任意过去的日期，包括几年前。开街（夹具 2026-08-01）之前、那天一张小票都没有的日子，
    /// 账本里画成静噪、点不开（`LedgerWall.adjusted` → `.beforeOpen`）；掌柜也不该给它摆一张「补收摊」。
    @Test(arguments: ["2019-03-01", "2026-07-31"])
    func closingADayBeforeTheStreetOpenedWithNoReceiptsIsRefused(_ day: String) async throws {
        try await AIC2Settings.keep {
            let w = try AIC1World()
            let before = w.fullDigest()
            let (result, turn) = await AIW3.call(w, .proposeDayClose, ["date": .string(day), "dry_run": true])
            #expect(result.error?.code == .invalid, "\(day) → \(result.json.rendered())")
            #expect(turn.blocks.isEmpty)
            // 不是 dry_run 也一样：不摆卡（改之前这里会摆出一张「补收摊」—— 摆了就按「算了」收掉，免得测试一直等）。
            let live = w.chat.begin(said: "把 \(day) 的摊补收了", at: w.clock.now, scrollsIntoView: false)
            let ctx = w.ctx("把 \(day) 的摊补收了", turn: live)
            let task = Task { @MainActor in await AIW3.registry().call(name: "propose_day_close", input: ["date": .string(day)], ctx: ctx) }
            for _ in 0..<500 where live.blocks.isEmpty { await Task.yield() }
            if let card = AIC1World.confirmCard(live) {
                Issue.record("\(day) 摆出了一张「\(card.title)」")
                w.previews.decline(card.previewID)
            }
            #expect(await task.value.error?.code == .invalid)
            #expect(w.previews.pendingIDs.isEmpty)
            #expect(w.fullDigest() == before)
        }
    }

    /// 正常用法照过：手动页面收得了的日子都照摆 —— 今天、昨天、这一期里过去的没收的日子（夹具 11.09 没登记、11.23 忘了收）、不点名日子。
    /// （用户裁定 H3-89 之前这里还钉着「开街之后不在这一期的、开街之前但那天有小票的也照收」：那几天改成拒，见 `AIW3RulingTests`。）
    @Test func closableDaysStillGetASlip() async throws {
        try await AIC2Settings.keep {
            let w = try AIC1World()
            for day in ["today", "yesterday", "2026-11-23", "2026-11-09"] {
                let (result, _) = await AIW3.call(w, .proposeDayClose, ["date": .string(day), "dry_run": true])
                #expect(result.value?["dry_run"]?.boolValue == true, "\(day) → \(result.json.rendered())")
            }
            let (bare, _) = await AIW3.call(w, .proposeDayClose, ["dry_run": true])
            #expect(bare.value?["date"]?.stringValue == "2026-11-23", "\(bare.json.rendered())")
        }
    }

    // MARK: - D4 还款超过欠款

    /// 清单 D4：通过 `propose_receipt` 还款超过欠款时不提示（`propose_iou` 会拒绝）。改之前：小李欠我 £200，说「小李还了 300」
    /// 照摆一张草稿；按了就记一张 £300 的还款，钱庄按人先借先还把它分给那张欠条，多出来的 £100 也挂在那张欠条上、记的时候一个字都不提
    /// （引擎那一下的实测见 `AIW3NewBehaviorTests.theEngineSwallowsTheExtraWithoutAWord`）。
    /// （红测那一趟这条叫 `repayingMoreThanTheOpenIOUIsRefusedAndPointsAtTheIOU`、还断言了 `instead`；查实先借先还之后判据收窄成
    /// 「超过加起来」、去掉了 `instead`，两个参数照旧是红的那两个。）
    @Test(arguments: [("got_back", "小李", 300.0), ("repaid", "小王", 400.0)])
    func repayingMoreThanAllOpenIOUsIsRefused(_ entry: String, _ who: String, _ amount: Double) async throws {
        let w = try AIC1World()
        let before = w.ledgerDigest()
        let (result, turn) = await AIW3.call(w, .proposeReceipt, ["entry": .string(entry), "merchant": .string(who), "amount": .number(amount), "dry_run": true])
        let error = try #require(result.error, "\(entry) \(who) \(amount) 应该拒：\(result.json.rendered())")
        #expect(error.code == .invalid)
        #expect(turn.blocks.isEmpty)
        #expect(w.ledgerDigest() == before)
    }

    /// 正常用法照过：不超过剩下的（结掉那张 / 结一部分）、几张加起来正好够（先借先还分着结）、这个人没有挂着的欠条（单记一张还款）、
    /// 别的币种，都照摆。
    @Test func ordinaryRepaymentsStillPass() async throws {
        let w = try AIC1World()
        // 小李再借 £100：两张加起来 £300，一次还 300 没有一张单独够，但分着结正好结清 —— 这种要照收（判据收窄的原因）。
        _ = try IOUEngine.addIOU(.owedToMe, who: "小李", amount: 100, currency: "GBP", date: w.clock.now, note: nil,
                                 context: w.context, actor: .me, now: w.clock.now)
        let cases: [AssistantJSON] = [
            ["entry": "got_back", "merchant": "小李", "amount": 200, "dry_run": true],
            ["entry": "got_back", "merchant": "小李", "amount": 150, "dry_run": true],
            ["entry": "got_back", "merchant": "小李", "amount": 300, "dry_run": true],
            ["entry": "repaid", "merchant": "小王", "amount": 300, "dry_run": true],
            ["entry": "got_back", "merchant": "W3 Nobody", "amount": 300, "dry_run": true],
            ["entry": "got_back", "merchant": "小李", "amount": 300, "currency": "EUR", "dry_run": true],
        ]
        for input in cases {
            let (result, _) = await AIW3.call(w, .proposeReceipt, input)
            #expect(result.value?["dry_run"]?.boolValue == true, "\(input.rendered()) → \(result.json.rendered())")
        }
        // 超过加起来（301）照样拒
        let over = await AIW3.call(w, .proposeReceipt, ["entry": "got_back", "merchant": "小李", "amount": 301, "dry_run": true])
        #expect(over.result.error?.code == .invalid)
    }

    // MARK: - D5 工资进账的自动存

    /// 清单 D5：工资进账会触发自动存钱，草稿卡和返回结果里都没提。夹具：日本机票每次发工资自动存 £300，还差 £400。
    @Test func salaryResultSaysWhatWasAutoSaved() async throws {
        let saved = StreetSettings.lastPaydayAt
        defer { StreetSettings.lastPaydayAt = saved }
        let w = try AIC1World()
        let (task, turn) = await w.start(ProposeReceiptTool(), ["entry": "income", "income_source": "salary", "amount": 3200, "merchant": "公司"],
                                         said: "工资 3200 到了")
        let card = try #require(AIC1World.draftCard(turn))
        #expect(w.previews.approve(card.previewID).status == .applied)
        let json = try #require(await task.value.value)
        #expect(json["status"]?.stringValue == "applied")
        let auto = json["auto_saved"]?.arrayValue ?? []
        #expect(auto.count == 1, "返回里要说自动存了哪几笔：\(json.rendered())")
        #expect(auto.first?["goal"]?.stringValue == "日本机票")
        #expect(auto.first?["amount"]?.doubleValue == 300)
        #expect(json.renderedCount <= AssistantToolName.proposeReceipt.maxResultChars)
    }

    @Test func salaryDryRunSaysWhatWouldBeAutoSaved() async throws {
        let w = try AIC1World()
        let (result, _) = await AIW3.call(w, .proposeReceipt, ["entry": "income", "income_source": "salary", "amount": 3200, "merchant": "公司", "dry_run": true])
        let effects = (result.value?["effects"]?.arrayValue ?? []).compactMap(\.stringValue)
        #expect(effects.contains { $0.contains("日本机票") && $0.contains("£300") }, "dry_run 要说会自动存：\(effects)")
    }

    /// 正常用法照过：不是工资的进账不触发自动存，返回里也没有那一格。
    @Test func nonSalaryIncomeSaysNothingAboutAutoSave() async throws {
        let w = try AIC1World()
        let (task, turn) = await w.start(ProposeReceiptTool(), ["entry": "income", "income_source": "transfer", "amount": 100, "merchant": "妈妈"],
                                         said: "妈妈转了 100")
        let card = try #require(AIC1World.draftCard(turn))
        w.previews.approve(card.previewID)
        let json = try #require(await task.value.value)
        #expect(json["status"]?.stringValue == "applied")
        #expect(json["auto_saved"] == nil)
    }

    // MARK: - D6 批量的「没给筛选」

    /// 清单 D6：「没给筛选就必须 all: true」把 `amount_min: 0`、`period: "all"` 也算作有筛选 —— 这两样一张都筛不掉。
    @Test(arguments: [
        #"{"action": "add_tag", "tag": "tax", "period": "all", "dry_run": true}"#,
        #"{"action": "add_tag", "tag": "tax", "amount_min": 0, "dry_run": true}"#,
        #"{"action": "delete", "period": "all", "amount_min": 0, "dry_run": true}"#,
    ])
    func filtersThatNarrowNothingStillNeedAllTrue(_ text: String) async throws {
        let w = try AIC1World()
        let (result, turn) = await AIW3.call(w, .proposeBulkEdit, try AssistantJSON.parse(text))
        #expect(result.error?.code == .invalid, "\(text) → \(result.json.rendered())")
        #expect(turn.blocks.isEmpty)
    }

    /// 正常用法照过：用户说了全部（`all: true`）、真筛得掉的条件（店、商户、金额下限 > 0）照常。
    @Test func realFiltersAndAllTrueStillPass() async throws {
        let w = try AIC1World()
        for text in [#"{"action": "add_tag", "tag": "tax", "period": "all", "all": true, "dry_run": true}"#,
                     #"{"action": "add_tag", "tag": "tax", "merchant": "Tesco", "period": "all", "dry_run": true}"#,
                     #"{"action": "add_tag", "tag": "tax", "amount_min": 50, "dry_run": true}"#,
                     #"{"action": "add_tag", "tag": "tax", "period": "this_period", "dry_run": true}"#] {
            let (result, _) = await AIW3.call(w, .proposeBulkEdit, try AssistantJSON.parse(text))
            #expect(result.value?["dry_run"]?.boolValue == true, "\(text) → \(result.json.rendered())")
        }
    }

    // MARK: - D7 批量贴纸

    /// 清单 D7（实测模型行为）：批量贴纸原来只支持 tax 和 aa（规格就是这么定的）。用户裁定 H3-90 开放了报销和线上（见 `AIW3RulingTests`）；
    /// 保修（要日子）和退款（翻金额符号）仍不开 —— 这里钉住这两样，说明里让模型知道它们只能一张张来（`descriptionsTellTheModelWhatItCannotGuess`）。
    @Test func bulkTagsStillLeaveWarrantyAndRefundToOneAtATime() async throws {
        let w = try AIC1World()
        for tag in ["warranty", "refund"] {
            for action in ["add_tag", "remove_tag"] {
                let (result, _) = await AIW3.call(w, .proposeBulkEdit, ["action": .string(action), "tag": .string(tag), "merchant": "Tesco", "dry_run": true])
                #expect(result.error?.code == .invalid, "\(action) \(tag) → \(result.json.rendered())")
            }
        }
    }

    // MARK: - D8 三小点

    /// 清单 D8 ①：关店的 dry_run 说规则「还指向这里」，实际（关店弹层 34 → `ShopsEngine.closeShop`）把规则改指到 App 推荐的那家。
    /// dry_run 照弹层那张单子说（`ShopConsequences.forClose`，同一个 `suggestedTarget`）。
    @Test func closeDryRunSaysWhereTheRulesGoLikeTheCloseSheet() async throws {
        let w = try AIC1World()
        let coffee = try #require(ShopNaming.resolve("Coffee", context: w.context))
        let target = try #require(ShopsEngine.suggestedTarget(for: coffee, context: w.context))
        let rules = ShopsEngine.closePreview(coffee, context: w.context).ruleMerchants.count
        try #require(rules > 0, "前提：夹具里有规则指着咖啡铺")
        // 弹层那张单子说的（`ShopConsequences.forClose`：「「星巴克」等 3 个商家以后归吃饭铺（可改）」）—— 规则改指的就是这一家。
        let sheet = ShopConsequences.forClose(coffee, redirectTo: target, context: w.context, lang: "zh-Hans")
        #expect(sheet.contains { $0.value.contains(ShopCopy.pu(target, lang: "zh-Hans")) }, "前提：弹层说规则改指 App 推荐的那家")
        let (result, _) = await AIW3.call(w, .proposeShop, ["action": "close", "shop": "Coffee", "dry_run": true])
        let value = try #require(result.value)
        let effects = (value["effects"]?.arrayValue ?? []).compactMap(\.stringValue)
        let name = ShopCopy.name(target, lang: "zh-Hans")
        #expect(effects.contains { $0.contains("\(rules)") && $0.contains(name) }, "要说 \(rules) 条规则改指到\(name)：\(effects)")
        #expect(effects.contains { $0.contains("还指着") } == false)
        #expect(value["preview"]?["rules_to"]?.stringValue == ShopNaming.displayName(target, lang: "zh-Hans"))
    }

    /// 清单 D8 ②（钉住现状）：带去页面的预填只生效一次 —— 页面取走之后再取是空的，而去处条一直写「填好了」。
    /// 修法（再点去处条时把同一份预填重新放上）见 `AIW3NewBehaviorTests`；去处条那颗钮的接线要总控合（W3-NOTES）。
    @Test func aPrefilledPageTakesTheSlotOnceWhileTheStripStillSaysFilledIn() async throws {
        let w = try AIC3World()
        let (result, turn) = await w.call(ProposeShopTool(), ["action": "create", "name": "W3宠物"], said: "开一家宠物店")
        #expect(result.c3Value?.c3Status == "awaiting_user")
        let strip = try #require(AIC3World.gostrip(turn))
        #expect(AssistantPagePrefill.takeNewShop()?.name == "W3宠物")      // 带去时那一页取走
        #expect(AssistantPagePrefill.takeNewShop() == nil)                  // 再点去处条进去：格子是空的
        #expect(strip.sub?.hasPrefix("填好了") == true)                     // 去处条还写着「填好了」
        AssistantPagePrefill.clear()
    }

    /// 清单 D8 ③：预览的计时从整句话开始算，不是从卡出现开始。这一句前面花了 3 分钟（模型在想 / 前一张卡等人按），
    /// 第二张卡摆出来 61 秒就被当成「4 分钟没动」，工具先回了 `awaiting_user`。
    @Test func aCardsClockStartsWhenTheCardAppears() async throws {
        let w = try AIC1World()
        let sentenceStart = w.clock.now
        w.clock.advance(180)
        let said = "电力设成 1640"
        let turn = w.chat.begin(said: said, at: sentenceStart, scrollsIntoView: false)
        let ctx = AssistantToolContext(modelContext: w.context, now: sentenceStart, lang: w.lang, utterance: said, turn: turn,
                                       screen: .idle, services: w.services)
        let task = Task { @MainActor in await AIW3.registry().call(name: "propose_budget", input: ["scope": "power", "amount": 1640], ctx: ctx) }
        for _ in 0..<500 where turn.blocks.isEmpty { await Task.yield() }
        let card = try #require(AIC1World.confirmCard(turn))
        w.clock.advance(61)
        w.previews.expireDue(now: w.clock.now)
        await AIC1World.settle()
        #expect(w.previews.outcome(card.previewID) == nil)
        #expect(w.previews.approve(card.previewID).status == .applied)
        let json = try #require(await task.value.value)
        #expect(json["status"]?.stringValue == "applied", "卡才摆出来 61 秒，工具不该先回 awaiting_user：\(json.rendered())")
    }

    /// D8 ③ 正常用法照过：卡摆出来满 4 分钟照旧提醒、再 10 分钟照旧过期（定时从卡出现那一刻起）。
    @Test func theNudgeAndExpiryStillComeFourAndFourteenMinutesAfterTheCard() async throws {
        let w = try AIC1World()
        let (task, turn) = await w.start(ProposeBudgetTool(), ["scope": "power", "amount": 1640], said: "电力设成 1640")
        let card = try #require(AIC1World.confirmCard(turn))
        w.clock.advance(AssistantLimits.previewNudgeAfter + 1)
        w.previews.expireDue(now: w.clock.now)
        #expect(await task.value.value?["status"]?.stringValue == "awaiting_user")
        w.clock.advance(AssistantLimits.previewExpiresAfterNudge)
        w.previews.expireDue(now: w.clock.now)
        #expect(card.state == .expired)
    }

    // MARK: - A4 合并店铺并到别的店

    /// 清单 A4：说「把咖啡并进订阅」，去处条写「咖啡 → 订阅」，打开的合并页预选的却是 App 自己推荐的店（`suggestedTarget`，夹具是吃饭铺）。
    /// 改之前交接时什么都没放（`prefilled: false`、`prefill: { clear() }`），去处条写「打开了」。
    @Test func mergeHandoffCarriesTheTargetTheModelNamed() async throws {
        let w = try AIC3World()
        let coffee = try w.shop("Coffee")
        let subs = try w.shop("Subs")
        let suggested = ShopsEngine.suggestedTarget(for: coffee, context: w.context)
        try #require(suggested != nil && suggested?.id != subs.id, "前提：App 自己推荐的不是订阅铺")
        let (result, turn) = await w.call(ProposeShopTool(), ["action": "merge", "shop": "Coffee", "into": "Subs"], said: "把咖啡并进订阅")
        #expect(result.c3Value?.c3Status == "awaiting_user")
        #expect(AssistantPagePrefill.slot != nil, "合并页要有一张带目标的交接条")
        let strip = try #require(AIC3World.gostrip(turn))
        #expect(strip.sub?.hasPrefix("填好了") == true, "去处条：\(strip.sub ?? "nil")")
        AssistantPagePrefill.clear()
    }

    // MARK: - C3 写入工具的说明

    /// 清单 C3 里写入的几条：没有说明的参数；`propose_rule.merchant` 是规则关键词不是筛选；`repaid` / `got_back` 结哪一张欠条；
    /// `propose_bill(edit)` 一次一格、哪几格能预填；`propose_shop` 哪几样预填；批量的 `handle` 跟读取那条共用说明（同一格覆盖、新的格收窄）；
    /// 批量贴纸是税、AA、报销、线上，保修和退款一张张来；收摊只收今天、昨天和这一期里的日子（H3-89 / H3-90 之后的说法）。
    @Test func descriptionsTellTheModelWhatItCannotGuess() throws {
        let definitions = try #require(AssistantToolCatalog.definitions?.arrayValue)
        let mine = Set(AIW3.writeTools.map(\.name.rawValue)).subtracting(["propose_undo"])
        #expect(mine.count == 12)
        for tool in definitions {
            guard let name = tool["name"]?.stringValue, mine.contains(name) else { continue }
            for (key, schema) in tool["input_schema"]?["properties"]?.objectValue ?? [:] where schema["description"] == nil {
                Issue.record("\(name).\(key) 没有说明文字")
            }
        }
        let ruleMerchant = AIW3.paramDescription("propose_rule", "merchant")
        #expect(ruleMerchant.contains("keyword") && !ruleMerchant.contains("substring"), "propose_rule.merchant：\(ruleMerchant)")
        let entry = AIW3.paramDescription("propose_receipt", "entry")
        #expect(entry.contains("got_back") && entry.contains("propose_iou"), "propose_receipt.entry：\(entry)")
        let iou = AIW3.toolDescription("propose_iou")
        #expect(iou.contains("first"), "propose_iou：\(iou)")
        let bill = AIW3.toolDescription("propose_bill")
        #expect(bill.contains("one field") && bill.contains("name, amount and note"), "propose_bill：\(bill)")
        let shop = AIW3.toolDescription("propose_shop")
        #expect(shop.contains("merge page with the target") && shop.contains("close sheet"), "propose_shop：\(shop)")
        let handle = AIW3.paramDescription("propose_bulk_edit", "handle")
        #expect(handle == AIW3.paramDescription("show_receipts", "handle"), "propose_bulk_edit.handle：\(handle)")
        #expect(handle.contains("replaces that part") && handle.contains("narrows"), "propose_bulk_edit.handle：\(handle)")
        let tag = AIW3.paramDescription("propose_bulk_edit", "tag")
        #expect(tag.contains("claim") && tag.contains("online") && tag.contains("propose_receipt_edit"), "propose_bulk_edit.tag：\(tag)")
        let close = AIW3.toolDescription("propose_day_close")
        #expect(close.contains("yesterday") && close.contains("this period") && !close.contains("before the street opened"),
                "propose_day_close：\(close)")
    }
}
