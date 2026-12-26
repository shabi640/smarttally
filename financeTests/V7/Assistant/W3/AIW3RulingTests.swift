//
//  AIW3RulingTests.swift
//  financeTests · v7 AI 接口批 · 第四轮 W3 追加：用户裁定之后（RULINGS H3-89 掌柜收摊的日子、H3-90 批量贴纸开放报销和线上）
//
//  先红后绿：这一份只用追加之前就有的接口，在没改的代码上编得过、跑得出红（红测那一趟见 W3-NOTES「用户裁定之后的追加」）。
//  内存库 + 稿图数据集（2026-11-24 周二 09:41；开街 2026-08-01；结账日 1 号 ⇒ 这一期 11.01–11.30；
//  日结单只有 11 月的：1–8、10–22 收了，9 号没登记、23 号忘了收；10 月及更早一张日结单都没有，所以那些日子 `canClose` 是真的）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@MainActor
private extension AIC1World {
    /// 记一张（日用铺、现在；可带地点）。
    func w3Receipt(_ merchant: String, _ amount: Double, location: ReceiptLocation? = nil) throws -> Transaction {
        let shop = try #require(ShopNaming.resolve("Grocery", context: context))
        let payment = try ReceiptWriter.pay(ReceiptDraft(shopID: shop.id, merchant: merchant, amount: amount, currencyCode: "GBP",
                                                         date: clock.now, source: ReceiptSource.manual, location: location),
                                            shop: shop, learn: false, context: context, now: clock.now)
        return try #require(transaction(payment.receiptID))
    }

    /// 把钟拨到 `day` 那天的 `hour:minute`（只往后拨）。
    func setClock(_ y: Int, _ m: Int, _ d: Int, _ hour: Int, _ minute: Int) {
        clock.advance(MockupFixture.date(y, m, d, hour, minute).timeIntervalSince(clock.now))
    }
}

@Suite(.v7Serial) @MainActor
struct AIW3RulingTests {

    // MARK: - H3-89 掌柜只收手动页面收得了的那几天

    /// 手动页面收得了的只有：今天（街区今天块的「收摊」）、昨天（街区「昨天忘了收摊」纸条）、这一期里过去的日子（账本墙那一格的「收摊」）。
    /// 别的日子 ⇒ `invalid`、什么都不摆、库不变；话里说这一期从哪天起、指去账本。改之前这几天都照摆一张「补收摊」。
    @Test(arguments: ["2026-10-31", "2026-10-15", "2026-08-02"])
    func daysTheLedgerAndTheStreetCannotCloseAreRefused(_ day: String) async throws {
        try await AIC2Settings.keep {
            let w = try AIC1World()
            let before = w.fullDigest()
            let (result, turn) = await AIW3.call(w, .proposeDayClose, ["date": .string(day), "dry_run": true])
            let error = try #require(result.error, "\(day) 应该拒：\(result.json.rendered())")
            #expect(error.code == .invalid)
            #expect(error.message.contains("2026-11-01") && error.message.contains("show_page(ledger)"), "\(day)：\(error.message)")
            #expect(result.json.renderedCount <= AssistantToolName.proposeDayClose.maxResultChars, "\(result.json.renderedCount)")
            #expect(turn.blocks.isEmpty)
            // 不是 dry_run 也一样：不摆卡（摆了就按「算了」收掉，免得测试一直等）。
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

    /// 开街之前的日子：那天有小票也不收了（原来 D3 照收「开街之前但那天有小票的」；现在它不在这一期、也不是昨天，账本墙和街区都收不了）。
    /// 话里说开街是哪天。
    @Test func aDayBeforeTheStreetOpenedIsRefusedEvenWithReceipts() async throws {
        try await AIC2Settings.keep {
            let w = try AIC1World()
            _ = try ReceiptWriter.pay(ReceiptDraft(shopID: try #require(ShopNaming.resolve("Coffee", context: w.context)).id,
                                                   merchant: "W3 Old", amount: 3, currencyCode: "GBP",
                                                   date: MockupFixture.date(2026, 7, 15, 12, 0), source: ReceiptSource.manual),
                                      shop: try #require(ShopNaming.resolve("Coffee", context: w.context)), learn: false,
                                      context: w.context, now: w.clock.now)
            for day in ["2026-07-15", "2026-07-31", "2019-03-01"] {
                let (result, turn) = await AIW3.call(w, .proposeDayClose, ["date": .string(day), "dry_run": true])
                let error = try #require(result.error, "\(day) 应该拒：\(result.json.rendered())")
                #expect(error.code == .invalid)
                #expect(error.message.contains("2026-08-01"), "\(day)：\(error.message)")
                #expect(result.json.renderedCount <= AssistantToolName.proposeDayClose.maxResultChars, "\(result.json.renderedCount)")
                #expect(turn.blocks.isEmpty)
            }
        }
    }

    /// 英文那两句（长一些）同样在 `propose_day_close` 的 220 字符里，也指去账本。
    @Test func englishRefusalsFitTheResultLimit() async throws {
        try await AIC2Settings.keep {
            let w = try AIC1World(lang: "en")
            for (day, mentions) in [("2026-10-31", "2026-11-01"), ("2019-03-01", "2026-08-01")] {
                let (result, _) = await AIW3.call(w, .proposeDayClose, ["date": .string(day), "dry_run": true])
                let error = try #require(result.error, "\(day) 应该拒：\(result.json.rendered())")
                #expect(error.code == .invalid)
                #expect(error.message.contains(mentions) && error.message.contains("show_page(ledger)"), "\(day)：\(error.message)")
                #expect(result.json.renderedCount <= AssistantToolName.proposeDayClose.maxResultChars, "\(day)：\(result.json.renderedCount)")
            }
        }
    }

    /// 跨期那一天：12 月 1 号上午，昨天（11.30，上一期的最后一天）照收 —— 街区纸条收得了；11.29、11.09 已经是上一期，不收。
    @Test func yesterdayAcrossThePeriodLineStillClosesButTheDayBeforeDoesNot() async throws {
        try await AIC2Settings.keep {
            let w = try AIC1World()
            w.setClock(2026, 12, 1, 10, 0)
            for day in ["yesterday", "2026-11-30", "today"] {
                let (result, _) = await AIW3.call(w, .proposeDayClose, ["date": .string(day), "dry_run": true])
                #expect(result.value?["dry_run"]?.boolValue == true, "\(day) → \(result.json.rendered())")
            }
            // 不点名日子（22:00 之前、昨天没收 ⇒ 补收昨天）也照收。
            let bare = await AIW3.call(w, .proposeDayClose, ["dry_run": true])
            #expect(bare.result.value?["date"]?.stringValue == "2026-11-30", "\(bare.result.json.rendered())")
            for day in ["2026-11-29", "2026-11-09"] {
                let (result, _) = await AIW3.call(w, .proposeDayClose, ["date": .string(day), "dry_run": true])
                let error = try #require(result.error, "\(day) 应该拒：\(result.json.rendered())")
                #expect(error.code == .invalid)
                #expect(error.message.contains("2026-12-01"), "\(day)：\(error.message)")
            }
        }
    }

    /// 按「好」时再判一次（同 `canClose` 那一下）：23:55 摆的「补收 11.30」，过了 0 点才按 —— 11.30 已经是前天、又是上一期，
    /// 手动也收不了 ⇒ `failed`，一个字节都不写。改之前照收。
    @Test func aCardLeftOpenPastMidnightIntoAnotherPeriodIsNotWritten() async throws {
        try await AIC2Settings.keep {
            let w = try AIC1World()
            w.setClock(2026, 12, 1, 23, 55)
            let (task, turn) = await w.start(ProposeDayCloseTool(), ["date": "2026-11-30"], said: "把 11.30 的摊补收了")
            let card = try #require(AIC1World.confirmCard(turn), "23:55 时 11.30 是昨天，照摆")
            w.clock.advance(10 * 60)
            let before = w.fullDigest()
            #expect(w.previews.approve(card.previewID).status == .failed)
            _ = await task.value
            #expect(w.fullDigest() == before)
            #expect(DayCloseEngine.canClose(dayKey: "2026-11-30", env: ProposeDayCloseTool.env(now: w.clock.now), context: w.context))
        }
    }

    /// 正常用法照过：同一张卡在当天按下去照收（23:55 摆、23:58 按）。
    @Test func aCardForYesterdayPressedBeforeMidnightStillCloses() async throws {
        try await AIC2Settings.keep {
            let w = try AIC1World()
            w.setClock(2026, 12, 1, 23, 55)
            let (task, turn) = await w.start(ProposeDayCloseTool(), ["date": "2026-11-30"], said: "把 11.30 的摊补收了")
            let card = try #require(AIC1World.confirmCard(turn))
            w.clock.advance(3 * 60)
            #expect(w.previews.approve(card.previewID).status == .applied)
            #expect(await task.value.value?["status"]?.stringValue == "applied")
            #expect(DayCloseEngine.canClose(dayKey: "2026-11-30", env: ProposeDayCloseTool.env(now: w.clock.now), context: w.context) == false)
        }
    }

    // MARK: - H3-90 批量贴纸开放「报销」和「线上」

    /// 工具定义的取值跟着加（`build-tools.py` 的 OVERRIDES；规格 `docs/v7/ai/spec/` 不动）。
    @Test func theToolDefinitionOffersClaimAndOnline() throws {
        let tag = try #require(AIW3.definition("propose_bulk_edit")?["input_schema"]?["properties"]?["tag"])
        #expect(tag["enum"]?.arrayValue?.compactMap(\.stringValue) == ["tax", "aa", "claim", "online"])
    }

    /// 报销照单张那一套判据（`StickerEngine.checkCanSet`：店里的普通正数小票）：退款（负数）、已经是报销的不算「会变的」，
    /// 卡上照现有批量贴纸那张卡印「不用动 · 另有 N 张…」（税和 AA 的批量也是这样跳过，不整批拒）。
    @Test func bulkClaimTagsPlainSpendsAndSkipsTheRestLikeTaxAndAA() async throws {
        try await AIC2Settings.keep {
            let w = try AIC1World()
            let a = try w.w3Receipt("W3 Claim Mart", 10)
            let b = try w.w3Receipt("W3 Claim Mart", 20)
            let refund = try w.w3Receipt("W3 Claim Mart", 5)
            _ = try StickerEngine.set(.refund, on: refund, context: w.context)
            let claimed = try w.w3Receipt("W3 Claim Mart", 30)
            _ = try IOUEngine.markClaim(claimed.id, context: w.context)
            let input: AssistantJSON = ["action": "add_tag", "tag": "claim", "merchant": "W3 Claim Mart"]
            let dry = await AIW3.call(w, .proposeBulkEdit, AIW3.with(input, "dry_run", true))
            #expect(dry.result.value?["count"]?.intValue == 2, "\(dry.result.json.rendered())")

            let (task, turn) = await w.start(ProposeBulkEditTool(), input, said: "把 W3 Claim Mart 的都标成报销")
            let card = try #require(AIC1World.confirmCard(turn), "应该摆卡：\(turn.blocks)")
            #expect(card.title.contains("报销"), "\(card.title)")
            #expect(card.lines.contains { $0.label == "钱庄" && $0.value.contains("不再算电力") }, "\(card.lines)")
            #expect(card.lines.contains { $0.label == "不用动" && $0.value.contains("2") }, "\(card.lines)")
            #expect(w.previews.approve(card.previewID).status == .applied)
            _ = await task.value
            #expect(a.isClaim && b.isClaim)
            #expect(refund.isClaim == false && refund.amount < 0)
        }
    }

    /// 撕「报销」：已到账的撕不掉（同 `StickerEngine.remove` 的 alreadySettled、单张的 `claimSettled`）⇒ 跳过；只剩到账的 ⇒ 一张都不用动，拒。
    @Test func bulkClaimRemovalSkipsPaidClaims() async throws {
        try await AIC2Settings.keep {
            let w = try AIC1World()
            let open = try w.w3Receipt("W3 Expense Co", 30)
            _ = try IOUEngine.markClaim(open.id, context: w.context)
            let paid = try w.w3Receipt("W3 Expense Co", 40)
            _ = try IOUEngine.markClaim(paid.id, context: w.context)
            _ = try IOUEngine.claimPaid(paid.id, received: nil, context: w.context, now: w.clock.now)
            let input: AssistantJSON = ["action": "remove_tag", "tag": "claim", "merchant": "W3 Expense Co"]
            let (task, turn) = await w.start(ProposeBulkEditTool(), input, said: "W3 Expense Co 的都不报了")
            let card = try #require(AIC1World.confirmCard(turn), "应该摆卡：\(turn.blocks)")
            #expect(card.lines.contains { $0.label == "不用动" && $0.value.contains("1") }, "\(card.lines)")
            #expect(w.previews.approve(card.previewID).status == .applied)
            _ = await task.value
            #expect(open.isClaim == false && open.settledAt == nil)
            #expect(paid.isClaim && paid.settledAt != nil)
            // 只剩到账的那张：一张都不用动 ⇒ invalid。
            let again = await AIW3.call(w, .proposeBulkEdit, AIW3.with(input, "dry_run", true))
            #expect(again.result.error?.code == .invalid, "\(again.result.json.rendered())")
        }
    }

    /// 线上：任何小票都能贴（`checkCanSet`），贴上时地点一起清（`TransactionManager.applySticker`）—— 卡上照说；撕掉照收。
    @Test func bulkOnlineAddsAndRemoves() async throws {
        try await AIC2Settings.keep {
            let w = try AIC1World()
            let located = try w.w3Receipt("W3 Web Shop", 12, location: ReceiptLocation(lat: 51.5, lon: -0.12, name: "W3 Street"))
            let plain = try w.w3Receipt("W3 Web Shop", 8)
            let input: AssistantJSON = ["action": "add_tag", "tag": "online", "merchant": "W3 Web Shop"]
            let (task, turn) = await w.start(ProposeBulkEditTool(), input, said: "W3 Web Shop 的都是网上买的")
            let card = try #require(AIC1World.confirmCard(turn), "应该摆卡：\(turn.blocks)")
            #expect(card.lines.contains { $0.label == "地图" && $0.value.contains("地点") }, "\(card.lines)")
            #expect(w.previews.approve(card.previewID).status == .applied)
            _ = await task.value
            #expect(located.isOnline && plain.isOnline)
            #expect(located.latitude == nil && located.locationName == nil)
            let off = await AIW3.call(w, .proposeBulkEdit, ["action": "remove_tag", "tag": "online", "merchant": "W3 Web Shop", "dry_run": true])
            #expect(off.result.value?["count"]?.intValue == 2, "\(off.result.json.rendered())")
        }
    }

    /// 英文卡同样照现有批量贴纸那张卡的写法。
    @Test func englishBulkClaimCardSaysWhereTheReceiptsGo() async throws {
        try await AIC2Settings.keep {
            let w = try AIC1World(lang: "en")
            _ = try w.w3Receipt("W3 Claim Mart", 10)
            let (task, turn) = await w.start(ProposeBulkEditTool(), ["action": "add_tag", "tag": "claim", "merchant": "W3 Claim Mart"],
                                             said: "mark W3 Claim Mart as claims")
            let card = try #require(AIC1World.confirmCard(turn), "应该摆卡：\(turn.blocks)")
            #expect(card.title.contains("Claim"), "\(card.title)")
            #expect(card.lines.contains { $0.label == "Bank" && $0.value.contains("power") }, "\(card.lines)")
            w.previews.decline(card.previewID)
            _ = await task.value
        }
    }
}
