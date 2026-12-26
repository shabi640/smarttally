//
//  AIN2PlaceCardTests.swift
//  financeTests · v7 AI 接口批 · 第二轮 N2：小票的地点名和付款卡名交给联网的掌柜（RULINGS F2-7 / 8 / 9）
//
//  · `get_receipt`：有地点名就给 `place`、有付款卡名就给 `card`；空的不出这一格。
//  · `find_receipts`：`fields` 点名 `place` / `card` 才给，默认行不变。
//  · 经纬度在任何只读接口（15 读取 + 9 展示 + 2 帮助）的返回里都搜不到；1.0 的储值账户 `accountName` 也搜不到。
//  · 同意卡两行、关于页联网那句、帮助 `keeper.cloud_consent` 照 F2-8 写。
//    2026-11-18 所有者定（总控转述）：同意卡、订阅页、设置小字不点名，说「掌柜 AI」；关于页、帮助照旧点名。「会发出去」多了第 5 小行（刷卡定店）。
//  内存库 + 稿图数据集；时间一律显式传 `MockupFixture.now`。
//  跑法：`bash scripts/v7/test.sh financeTests/AIN2PlaceCardTests`
//

import Testing
import Foundation
import SwiftData
@testable import finance

@MainActor
private struct N2World {
    let container: ModelContainer
    let context: ModelContext
    let presenter: AssistantPresenter
    let services: AssistantServices
    let registry: AssistantToolRegistry

    var now: Date { MockupFixture.now }

    init() throws {
        MockupFixture.apply(settings: ())
        container = try SharedModelContainer.makeInMemoryContainer()
        context = ModelContext(container)
        try MockupFixture.seed(into: context, lang: "zh-Hans")
        presenter = AssistantPresenter()                 // 没有路由：画在会话流里的几种照常，跳页面的回 unavailable
        services = AssistantServices(presenter: presenter, handles: AssistantHandleStore(),
                                     help: AssistantHelpIndex.bundled, eval: AssistantEvalState())
        registry = AssistantToolRegistry(tools: AssistantShowTools.tools + AssistantReadToolsLedger.tools + AssistantReadToolsNumbers.tools
                                             + AssistantReadToolsMore.tools + AssistantHelpTools.tools)
    }

    func call(_ name: AssistantToolName, _ input: AssistantJSON, lang: String = "zh-Hans") async -> AssistantToolResult {
        let ctx = AssistantToolContext(modelContext: context, now: now, lang: lang, utterance: "测试", services: services)
        return await registry.call(name: name.rawValue, input: input, ctx: ctx)
    }

    /// 插一张小票（今天 09:00，咖啡铺），存盘。
    @discardableResult
    func receipt(merchant: String, place: String?, card: String?, latitude: Double? = nil, longitude: Double? = nil,
                 accountName: String? = nil) throws -> Transaction {
        let t = Transaction(amount: 4.35, currencyCode: "GBP", merchant: merchant, date: MockupFixture.date(2026, 11, 24, 9, 0),
                            category: "Coffee", latitude: latitude, longitude: longitude, locationName: place, cardName: card,
                            createdAt: MockupFixture.date(2026, 11, 24, 9, 1), accountName: accountName, source: ReceiptSource.manual)
        context.insert(t)
        try context.save()
        return t
    }
}

private extension AssistantToolResult {
    var n2Value: AssistantJSON? { if case .ok(let v) = self { return v }; return nil }
}

@Suite(.v7Serial) @MainActor
struct AIN2PlaceCardTests {

    // MARK: get_receipt：有就给，没有不出

    @Test func getReceiptGivesPlaceAndCardWhenSaved() async throws {
        let w = try N2World()
        let t = try w.receipt(merchant: "N2 咖啡馆", place: "河边街 12 号", card: "Visa 0042")
        let value = try #require(await w.call(.getReceipt, ["id": .string(t.id.uuidString)]).n2Value)
        let receipt = try #require(value["receipt"])
        #expect(receipt["place"]?.stringValue == "河边街 12 号")
        #expect(receipt["card"]?.stringValue == "Visa 0042")
        #expect(value.renderedCount <= AssistantToolName.getReceipt.maxResultChars)
    }

    @Test func getReceiptLeavesOutEmptyPlaceAndCard() async throws {
        let w = try N2World()
        let none = try w.receipt(merchant: "N2 无地点", place: nil, card: nil)
        let blank = try w.receipt(merchant: "N2 空白", place: "   ", card: "")
        for t in [none, blank] {
            let value = try #require(await w.call(.getReceipt, ["id": .string(t.id.uuidString)]).n2Value)
            let receipt = try #require(value["receipt"])
            #expect(receipt["place"] == nil, "\(t.merchant) 出了空的 place")
            #expect(receipt["card"] == nil, "\(t.merchant) 出了空的 card")
            let text = value.rendered()
            #expect(text.contains("\"\"") == false)
        }
    }

    /// 截法同 `AssistantRow`：地点名 40 字、卡名 24 字，超了末尾换成「…」。
    @Test func getReceiptClipsLongPlaceAndCard() async throws {
        let w = try N2World()
        let t = try w.receipt(merchant: "N2 长名", place: String(repeating: "长", count: 60), card: String(repeating: "C", count: 30))
        let value = try #require(await w.call(.getReceipt, ["id": .string(t.id.uuidString)]).n2Value)
        let receipt = try #require(value["receipt"])
        let place = receipt["place"]?.stringValue ?? ""
        let card = receipt["card"]?.stringValue ?? ""
        #expect(place.count == AssistantRow.placeLimit)
        #expect(place.hasSuffix("…"))
        #expect(card.count == AssistantRow.cardLimit)
        #expect(card.hasSuffix("…"))
    }

    // MARK: find_receipts：点名才给

    @Test func findReceiptsGivesPlaceAndCardOnlyWhenNamed() async throws {
        let w = try N2World()
        let t = try w.receipt(merchant: "N2 点名咖啡", place: "河边街 12 号", card: "Visa 0042")
        let base: AssistantJSON = ["merchant": "N2 点名咖啡", "from": "2026-11-24", "to": "2026-11-24"]

        let plain = try #require(await w.call(.findReceipts, base).n2Value)
        let plainRow = try #require(plain["rows"]?.arrayValue?.first)
        #expect(plainRow["merchant"]?.stringValue == t.merchant)
        #expect(plainRow["place"] == nil)
        #expect(plainRow["card"] == nil)

        var onlyPlace = base.objectValue ?? [:]
        onlyPlace["fields"] = ["place"]
        let p = try #require(await w.call(.findReceipts, .object(onlyPlace)).n2Value)
        let pRow = try #require(p["rows"]?.arrayValue?.first)
        #expect(pRow["place"]?.stringValue == "河边街 12 号")
        #expect(pRow["card"] == nil)

        var onlyCard = base.objectValue ?? [:]
        onlyCard["fields"] = ["card"]
        let c = try #require(await w.call(.findReceipts, .object(onlyCard)).n2Value)
        let cRow = try #require(c["rows"]?.arrayValue?.first)
        #expect(cRow["card"]?.stringValue == "Visa 0042")
        #expect(cRow["place"] == nil)

        // 点名了、小票上却是空的 ⇒ 不出这一格
        let empty = try w.receipt(merchant: "N2 点名空白", place: nil, card: nil)
        let e = try #require(await w.call(.findReceipts, ["merchant": .string(empty.merchant), "fields": ["place", "card"]]).n2Value)
        let eRow = try #require(e["rows"]?.arrayValue?.first)
        #expect(eRow["place"] == nil)
        #expect(eRow["card"] == nil)
    }

    /// 工具定义里 `find_receipts.fields` 的取值表有 card / place（规格原样），App 认得同一份。
    @Test func toolDefinitionListsPlaceAndCard() throws {
        let tool = try #require(AssistantToolCatalog.definitions?.arrayValue?.first { $0["name"]?.stringValue == "find_receipts" })
        let values = (tool["input_schema"]?["properties"]?["fields"]?["items"]?["enum"]?.arrayValue ?? []).compactMap(\.stringValue)
        #expect(values == ["time", "note", "tags", "kind", "card", "place", "source", "created"])
        #expect(Set(values) == Set(AssistantRow.Field.allCases.map(\.rawValue)))
    }

    // MARK: 经纬度在任何只读接口里都搜不到

    /// 一张带坐标、地点名、卡名、储值账户名的小票；27 个只读接口（第四轮 W8 加了 get_exchange_rate）各调一遍（指着它的那几个用它的 id / 日期），
    /// 对整个返回做字符串断言：坐标的数字、`latitude` / `longitude` 键名、储值账户名都不出现。
    @Test func coordinatesNeverLeaveThroughAnyReadTool() async throws {
        let w = try N2World()
        let t = try w.receipt(merchant: "N2 坐标咖啡", place: "河边街 12 号", card: "Visa 0042",
                              latitude: 51.519873, longitude: -0.098765, accountName: "N2储值账户")
        let id = AssistantJSON.string(t.id.uuidString)
        let inputs: [(AssistantToolName, AssistantJSON)] = [
            (.showReceipts, ["merchant": "N2 坐标咖啡"]), (.showReceipt, ["id": id]), (.showPage, ["page": "street"]),
            (.showStatement, [:]), (.showTrend, [:]), (.showDay, ["date": "2026-11-24"]), (.showExport, ["kind": "csv"]),
            (.askChoice, ["question": "哪个？", "options": ["甲", "乙"]]), (.showHelp, ["id": "keeper.cloud_consent"]),
            (.getOverview, [:]), (.getSpending, [:]), (.getBudget, [:]),
            (.findReceipts, ["merchant": "N2 坐标咖啡", "fields": ["time", "note", "tags", "kind", "card", "place", "source", "created"]]),
            (.findReceipts, ["period": "today", "limit": 20, "fields": ["card", "place"]]),
            (.getReceipt, ["id": id]), (.getDay, ["date": "2026-11-24"]), (.getBank, [:]), (.getBills, [:]), (.getShops, [:]),
            (.getHistory, [:]), (.getSettings, [:]), (.getRules, [:]), (.getTaxBox, [:]), (.getWarranties, [:]), (.getRewards, [:]),
            (.getExchangeRate, [:]),                                     // 第四轮 W8 加的只读工具（没有汇率表时回 unavailable，照样查一遍）
            (.helpSearch, ["query": "位置"]), (.helpGet, ["id": "keeper.cloud_consent"]),
        ]
        let readOnly = Set(AssistantToolName.allCases.filter { [.present, .read, .help].contains($0.kind) })
        #expect(Set(inputs.map(\.0)) == readOnly, "每个只读接口都要调到")
        let banned = ["51.5198", "51.519", "0.098765", "0.09876", "latitude", "longitude", "N2储值账户", "accountName"]
        var placeSeen = false
        for (name, input) in inputs {
            let text = await w.call(name, input).json.rendered()
            for b in banned where text.contains(b) {
                Issue.record("\(name.rawValue) 的返回里有「\(b)」：\(text.prefix(300))")
            }
            if text.contains("河边街 12 号") { placeSeen = true }
        }
        #expect(placeSeen, "地点名一次都没出现：这条断言没量到东西")
    }

    // MARK: 同意卡 · 关于页 · 帮助

    /// 第四轮 W7：「会发出去」那一行照 RULINGS H3-85 按类别写全（改了 F10-77）；小票那一截的六样格照旧在里面（F2-8）。
    /// R7A（2026-11-17）：分成四小行（第二小行就是原来那一截，类别和先后一个没动）。
    /// 2026-11-18：多了第 5 小行（刷卡定店，所有者点过头的字）；关于页联网那一截改点名「掌柜 AI 用的是美国 Anthropic 公司的 Claude」（所有者定，总控转述）。
    @Test func consentCardLinesFollowF2() {
        #expect(AssistantConsentCopy.sent("zh-Hans").value
                == "你说的话：这一句，连同这段对话前面几轮（你说的和掌柜答的）\n掌柜查到的账：小票（商家、金额、日期、备注、地点名、付款卡名）、欠条和上面的人名、固定账单、进账、存钱目标、保修的物品、规则、改动记录、设置；用到的几个数\n每句带一行背景：日期、时刻和时区，语言，主币种，结账日和这一期，店名，你在看哪一页，最近一张小票的编号，摆着没按的草稿卡\n订阅：状态和续费日（取消了的是到期日）\n刷卡记的账：没有规则的商家名和你的店名，给掌柜 AI 定店")
        #expect(AssistantConsentCopy.sent("en").value
                == "What you say: this message and this chat's earlier turns\nWhat the Keeper looks up: receipts (merchant, amount, date, note, place, card), IOUs and the names on them, fixed bills, income, savings goals, warranty items, rules, change history, settings; the few numbers used\nContext each time: date, time and time zone, language, home currency, period start and dates, shop names, current page, latest receipt number, unconfirmed drafts\nSubscription: status and renewal or expiry date\nCard payments with no rule: merchant name and your shop names, for Keeper AI to pick a shop")   // R7A：英文照设计补稿 i18n-en-11.js
        #expect(AssistantConsentCopy.notSent("zh-Hans").value == "整本账 · 备份 · 小票照片")
        #expect(AssistantConsentCopy.notSent("en").value == "the whole ledger · backups · photos")
        for lang in ["zh-Hans", "en"] {
            let never = AssistantConsentCopy.notSent(lang).value
            #expect(never.contains("位置") == false && never.contains("location") == false)
        }
    }

    /// 关于页（72）：新稿把联网 / 没联网两种情况写在同一句里（第三轮 S4）；「位置只存本地」去掉（F2-8），联网那一截说清发什么、不发什么。
    @Test func aboutLineCoversBothCasesWithoutLocalOnlyLocations() {
        let zh = AboutPrivacyCopy.keeperLine(lang: "zh-Hans").text
        #expect(zh.contains("位置只存本地") == false)
        // 第四轮 W7（总控照 RULINGS H3-85 推的同类）：「查到的小票」→「查到的账」，英文 records。
        #expect(zh.contains("掌柜联网了：你说的话和它查到的账发给掌柜 AI 去读，掌柜 AI 用的是美国 Anthropic 公司的 Claude；整本账、备份、小票照片不发。"))
        #expect(zh.contains("掌柜没联网：用手机自带的，不上传任何一张小票。"))
        let en = AboutPrivacyCopy.keeperLine(lang: "en").text
        #expect(en.contains("Locations stay local") == false)
        #expect(en.contains("the full ledger, backups and receipt photos never do"))
    }

    /// 帮助「掌柜的话会发到哪里」与同意卡逐项一致：卡上「会发」的六样小票格都在，「不会发」的三样都在，不再说位置 / 地点名 / 卡名不发。
    @Test func consentHelpMatchesTheCard() throws {
        let section = try #require(AssistantHelpIndex.bundled.section("keeper.cloud_consent"))
        let zh = section.paras.map { $0.body.zh }.joined(separator: "\n")
        let en = section.paras.map { $0.body.en }.joined(separator: "\n")
        for item in ["商家", "金额", "日期", "备注", "地点名", "付款卡名", "整本账", "备份", "小票照片"] {
            #expect(zh.contains(item), "帮助里没有「\(item)」")
        }
        for item in ["merchant", "amount", "date", "note", "place name", "card name", "whole ledger", "backups", "receipt photos"] {
            #expect(en.contains(item), "help is missing \(item)")
        }
        #expect(zh.contains("位置、备份") == false)
        #expect(zh.contains("付款卡名也不会") == false)
        #expect(en.contains("locations, backups") == false)
        #expect(en.contains("aren't handed over") == false)
    }
}
