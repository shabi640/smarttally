//
//  AIB1ShowPageTests.swift
//  financeTests · v7 AI 接口批 · B1：`show_page` 的 35 个目的地、busy、对象解析、「打开那天 / 打开趋势」（规格 §4.3；契约 §2.8）
//
//  期望表是对着规格 §4.3 的表**另写一遍**的（不调 `AssistantPageTargets`），每个目的地开一个新路由，看它落到哪个频道 / 哪一页 / 哪张弹层。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIB1ShowPageTests {

    /// 规格 §4.3：page → 落到哪儿。要对象的那几个给出夹具里那一行的名字和 id。
    enum Landing: Equatable {
        case channel(STChannel)
        case pushed(STChannel, STRoute)
        case sheet(STSheet)
        case onboarding
    }

    struct Objects {
        var shop: TransactionCategory
        var rule: CategoryRule
        var bill: RecurringTemplate
        /// 今天到日子的「先问我」账单（FX-D / R2-L5：`sheet_due_bill` 只给它开，原来用的是第一条账单 —— 夹具里是停着的 Spotify）。
        var dueBill: RecurringTemplate
        var iou: IOURow
        var claim: IOURow
        var warranty: WarrantyItem
        var goal: VaultGoal
    }

    func objects(_ w: B1World) throws -> Objects {
        let c = w.context
        let shop = try #require(ShopNaming.resolve("Coffee", context: c))
        let rules = RulesEngine.rules(context: c)
        let rule = try #require((rules.mine + rules.learned).first, "夹具要有规则")
        let bill = try #require(BillsEngine.all(context: c).first, "夹具要有固定账单")
        // 夹具里此刻没有到日子的账单：拿一条在跑的「先问我」把下一张挪到今天（存进库，之后的指纹从这里起算）
        let dueBill = try #require(BillsEngine.all(context: c).first { $0.askFirst && $0.isActive }, "夹具要有在跑的「先问我」账单")
        if !BillsEngine.isDue(dueBill, now: B1World.now) {
            dueBill.nextDueDate = StreetClock.startOfDay(B1World.now)
            try c.save()
        }
        let rows = IOUEngine.allRows(context: c)
        let iou = try #require(rows.first { $0.kind != .claim }, "夹具要有欠条")
        let claim = try #require(rows.first { $0.kind == .claim }, "夹具要有报销")
        let warranty = try #require(StickerEngine.warranties(context: c).first, "夹具要有保修")
        let goal = try #require(VaultEngine.goals(context: c).first, "夹具要有金库目标")
        return Objects(shop: shop, rule: rule, bill: bill, dueBill: dueBill, iou: iou, claim: claim, warranty: warranty, goal: goal)
    }

    func expectations(_ o: Objects) -> [(AssistantPage, AssistantJSON, Landing)] {
        let k = STChannel.keeper
        return [
            (.street, [:], .channel(.street)), (.board, [:], .channel(.board)), (.ledger, [:], .channel(.ledger)), (.keeper, [:], .channel(.keeper)),
            (.settings, [:], .pushed(k, .settings)), (.search, [:], .pushed(k, .search(nil))),
            (.shops, [:], .pushed(k, .shops)), (.shop, ["id": "咖啡铺"], .pushed(k, .shop(o.shop.id))), (.newShop, [:], .pushed(k, .newShop)),
            (.rules, [:], .pushed(k, .rules)), (.rule, ["id": .string(o.rule.merchantKeyword)], .pushed(k, .rule(o.rule.id))),
            (.bills, [:], .pushed(k, .bills)), (.bill, ["id": .string(o.bill.merchant)], .pushed(k, .bill(o.bill.id))),
            (.history, [:], .pushed(k, .history)),
            (.taxbox, [:], .pushed(k, .taxbox)), (.warranties, [:], .pushed(k, .warranties)),
            (.warranty, ["id": .string(o.warranty.name)], .pushed(k, .warranty(o.warranty.id))),
            (.items, [:], .pushed(k, .items)), (.widgets, [:], .pushed(k, .widgetsGallery(page: 0))), (.about, [:], .pushed(k, .about)),
            (.bankIOUs, [:], .pushed(k, .bank(.ious))), (.bankIncome, [:], .pushed(k, .bank(.income))), (.bankVault, [:], .pushed(k, .bank(.vault))),
            // 欠条 / 报销用完整 UUID：夹具小票的 UUID 只在末尾几位不同，短 id 会撞（见 B1-NOTES ⑤）。
            (.iou, ["id": .string(o.iou.id.uuidString)], .pushed(k, .iou(o.iou.id))),
            (.claim, ["id": .string(o.claim.id.uuidString)], .pushed(k, .claim(o.claim.id))),
            (.streetCurrency, ["currency": "jpy"], .pushed(.street, .street(currency: "JPY"))),
            (.sheetPower, [:], .sheet(.power)), (.sheetBillingDay, [:], .sheet(.period)),
            (.sheetLimit, ["id": "Coffee"], .sheet(.limit(shopID: o.shop.id))),
            (.sheetDueBill, ["id": .string(o.dueBill.id.uuidString)], .sheet(.dueBill(o.dueBill.id))),
            (.sheetVaultSave, ["id": .string(o.goal.name)], .sheet(.vaultSave(goalID: o.goal.id, withdraw: false))),
            (.sheetIncomeAdd, [:], .sheet(.incomeAdd)), (.sheetNewGoal, [:], .sheet(.newGoal)), (.sheetReorderShops, [:], .sheet(.reorderShops)),
            (.onboarding, [:], .onboarding),
        ]
    }

    func landing(_ router: AppRouter) -> Landing? {
        if router.onboarding != nil { return .onboarding }
        if let sheet = router.sheet { return .sheet(sheet) }
        if let top = router.path.last { return .pushed(router.channel, top) }
        return .channel(router.channel)
    }

    @Test func allThirtyFiveDestinationsLandWhereTheSpecSays() async throws {
        let setup = try B1World()
        let table = expectations(try objects(setup))
        #expect(table.count == 35)
        #expect(Set(table.map(\.0)) == Set(AssistantPage.allCases))
        for page in table.map(\.0) {
            // 每次重种一份库（店等行的 UUID 每次都是新的），期望也按这一份重算。
            let w = try B1World()
            guard let entry = expectations(try objects(w)).first(where: { $0.0 == page }) else { continue }
            let (extra, expected) = (entry.1, entry.2)
            w.router.go(.board)                           // 从别的频道说话：跳过去的那一页照样落在掌柜频道的栈上
            let before = w.fingerprint()
            var input: [String: AssistantJSON] = extra.objectValue ?? [:]
            input["page"] = .string(page.rawValue)
            let result = await w.call(.showPage, .object(input))
            let value = try #require(result.b1OK, "\(page.rawValue)：\(result.json.rendered())")
            #expect(landing(w.router) == expected, "\(page.rawValue)")
            #expect(value["shown"]?.boolValue == true)
            #expect(value["surface"]?.stringValue == "page")
            #expect(value["view"]?.stringValue == page.rawValue)
            let title = value["title"]?.stringValue ?? ""
            #expect(title.isEmpty == false && title.count <= 20, "\(page.rawValue) 的 title「\(title)」")
            #expect(value.renderedCount <= AssistantToolName.showPage.maxResultChars, "\(page.rawValue)")
            #expect(w.fingerprint() == before, "\(page.rawValue) 写了库")
            #expect(w.context.hasChanges == false)
            // 跳成了留一条去处条（新手引导没有能「再去一次」的目标，不留）；日志一条。
            if page == .onboarding {
                #expect(w.blocks.isEmpty)
            } else {
                guard case .gostrip(let strip)? = w.blocks.last else { Issue.record("\(page.rawValue) 没留去处条"); continue }
                #expect(strip.title == title)
                #expect(strip.sub == KeeperChatCopy.alreadyTookYou("zh-Hans"))
            }
            let log = w.services.eval.presented
            #expect(log.count == 1)
            #expect(log.first?["view"]?.stringValue == page.rawValue)
            #expect(log.first?["filter"]?["page"]?.stringValue == page.rawValue)
            #expect((log.first?["filter"]?["id"] != nil) == page.needsID, "\(page.rawValue) 的日志 id")
        }
    }

    @Test func noDestinationIsADestructiveSheetOrTheMergePage() async throws {
        let w = try B1World()
        let o = try objects(w)
        for (page, extra, _) in expectations(o) {
            var input = extra.objectValue ?? [:]
            input["page"] = .string(page.rawValue)
            guard case .success(let target) = AssistantPageTargets.resolve(page, id: input["id"]?.stringValue,
                                                                             currency: input["currency"]?.stringValue, ctx: w.ctx()) else {
                Issue.record("\(page.rawValue) 解析失败"); continue
            }
            switch target.destination {
            case .sheet(.deleteEntry), .sheet(.deleteBill), .sheet(.closeShop), .sheet(.keeperConfirm), .route(.merge, _):
                Issue.record("\(page.rawValue) 落到了故意不开放的地方")
            default: break
            }
        }
        #expect(AssistantPage(rawValue: "merge") == nil)
        #expect(AssistantPage(rawValue: "close") == nil)
        #expect(AssistantPage(rawValue: "delete_entry") == nil)
    }

    @Test func busyDoesNotJumpAndLeavesAWaitingStub() async throws {
        // ① 开着一张弹层。
        let w = try B1World()
        w.router.present(.power)
        w.router.setPath([.history], for: .ledger)
        let before = w.fingerprint()
        let result = await w.call(.showPage, ["page": "sheet_billing_day"])
        #expect(result.b1Code == .busy)
        #expect(result.error?.message == KeeperChatCopy.busy("zh-Hans"))
        #expect(w.router.sheet == .power)                    // 没被关掉、没被换掉
        #expect(w.router.path(for: .ledger) == [.history])    // 别的频道的栈没被清（没走深链）
        #expect(w.router.path.isEmpty)
        #expect(w.services.eval.presented.isEmpty)
        guard case .stub(let stub)? = w.blocks.last else { Issue.record("没留「等着」"); return }
        #expect(stub.title == "结账日")
        #expect(stub.sub == KeeperChatCopy.sheetOpenNotInterrupting("zh-Hans"))
        #expect(stub.style == .off)
        #expect(w.fingerprint() == before)

        // ② 栈顶是进店页（可能填到一半）。
        let p = try B1World()
        p.router.push(.shopPay(shopID: nil, draft: nil))
        #expect(await p.call(.showPage, ["page": "settings"]).b1Code == .busy)
        #expect(p.router.path == [.shopPay(shopID: nil, draft: nil)])
        #expect(await p.call(.showHelp, ["id": "period.set_billing_day"]).b1Code == .busy)

        // ③ 画在会话流里的卡不受 busy 限制。
        p.presenter.source.statement = { _, _, _ in AIB1ShowToolsTests.october }
        #expect(await p.call(.showStatement, [:]).isError == false)
    }

    @Test func doesNotClearStacksOrDismissAnything() async throws {
        let w = try B1World()
        w.router.setPath([.history], for: .ledger)
        w.router.setPath([.items], for: .street)
        _ = await w.call(.showPage, ["page": "ledger"])
        #expect(w.router.channel == .ledger)
        #expect(w.router.path(for: .ledger) == [.history])
        #expect(w.router.path(for: .street) == [.items])
        w.router.go(.keeper)
        _ = await w.call(.showPage, ["page": "bills"])
        #expect(w.router.path(for: .keeper) == [.bills])
        #expect(w.router.path(for: .ledger) == [.history])
    }

    @Test func idsThatDoNotResolve() async throws {
        let w = try B1World()
        #expect(await w.call(.showPage, ["page": "shop"]).b1Code == .invalid)
        #expect(await w.call(.showPage, ["page": "shop", "id": "  "]).b1Code == .invalid)
        #expect(await w.call(.showPage, ["page": "shop", "id": "不存在的店"]).b1Code == .notFound)
        #expect(await w.call(.showPage, ["page": "bill", "id": "deadbeefdead"]).b1Code == .notFound)
        #expect(await w.call(.showPage, ["page": "street_currency"]).b1Code == .invalid)
        #expect(await w.call(.showPage, ["page": "street_currency", "currency": "pounds"]).b1Code == .invalid)
        #expect(await w.call(.showPage, ["page": "merge"]).b1Code == .invalid)
        #expect(await w.call(.showPage, [:]).b1Code == .invalid)
        #expect(await w.call(.showPage, ["page": 3]).b1Code == .invalid)
        #expect(w.router.path.isEmpty)
        #expect(w.router.sheet == nil)
        #expect(w.blocks.isEmpty)
    }

    @Test func withoutARouterJumpsAreUnavailable() async throws {
        let w = try B1World(withRouter: false)
        let result = await w.call(.showPage, ["page": "bills"])
        #expect(result.b1Code == .unavailable)
        #expect(w.services.eval.presented.isEmpty)
        #expect(w.blocks.isEmpty)
    }

    @Test func namedItemPickingRules() throws {
        let a = UUID(), b = UUID(), c = UUID()
        let items = [AssistantNamedItem(id: a, names: ["阿明"], title: "阿明", isOpen: false),
                     AssistantNamedItem(id: b, names: ["阿明"], title: "阿明", isOpen: true),
                     AssistantNamedItem(id: c, names: ["小李"], title: "小李", isOpen: true)]
        // 两张同名、只有一张还挂着 → 取挂着的那张。
        #expect(try AssistantNamedItem.pick("阿明", from: items, lang: "zh-Hans").get().id == b)
        #expect(try AssistantNamedItem.pick(AssistantShortID.short(c), from: items, lang: "zh-Hans").get().id == c)
        #expect(try AssistantNamedItem.pick(c.uuidString, from: items, lang: "zh-Hans").get().id == c)
        #expect(try AssistantNamedItem.pick("李", from: items, lang: "zh-Hans").get().id == c)
        // 两张都挂着 → ambiguous + 候选（短 id + 名字）。
        let both = items.map { var i = $0; i.isOpen = true; return i }
        guard case .failure(let error) = AssistantNamedItem.pick("阿明", from: both, lang: "zh-Hans") else { Issue.record("该 ambiguous"); return }
        #expect(error.code == .ambiguous)
        #expect(error.candidates.count == 2)
        #expect(error.candidates.first?["id"]?.stringValue?.count == 8)
        if case .failure(let e) = AssistantNamedItem.pick("没有", from: items, lang: "zh-Hans") { #expect(e.code == .notFound) } else { Issue.record("该 not_found") }
    }

    // MARK: 用户点了卡上的钮（`follow`）

    @Test func openThatDayInThePeriodExpandsTheLedgerCell() throws {
        let w = try B1World()
        #expect(w.presenter.follow(.ledgerDay(dayKey: "2026-11-08"), now: B1World.now))
        #expect(AssistantPrefill.ledgerOpenDay == "2026-11-08")
        #expect(w.router.channel == .ledger)
        #expect(w.router.path.isEmpty)
        AssistantPrefill.reset()
    }

    @Test func openThatDayOutsideThePeriodFallsBackToSearch() throws {
        let w = try B1World()
        #expect(w.presenter.follow(.ledgerDay(dayKey: "2026-10-08"), now: B1World.now))
        #expect(AssistantPrefill.ledgerOpenDay == nil)
        #expect(w.router.channel == .ledger)
        var filter = SearchFilterState()
        filter.dateFrom = "2026-10-08"
        filter.dateTo = "2026-10-08"
        filter.kinds = [.spend, .refund, .bill]      // FX-D（R2-M5）：只看算进花掉的三档，张数 = 卡上的张数（原来只带日期）
        #expect(w.router.path == [.search(filter)])

        // 账本频道压着别的页：也走搜索，不清栈。
        let s = try B1World()
        s.router.setPath([.trend], for: .ledger)
        #expect(s.presenter.follow(.ledgerDay(dayKey: "2026-11-08"), now: B1World.now))
        #expect(s.router.path(for: .ledger).first == .trend)
        #expect(s.router.path(for: .ledger).count == 2)
    }

    @Test func openTrendCarriesTheCardsSwitches() throws {
        let w = try B1World()
        w.turn.add(.trend(KeeperTrendCardModel(data: AIB1ShowToolsTests.trend)))
        #expect(w.presenter.follow(.route(.trend, channel: .ledger)))
        #expect(AssistantPrefill.trend == AssistantPrefill.Trend(share: .current, excludeFixed: true))
        #expect(w.router.channel == .ledger)
        #expect(w.router.path == [.trend])
        AssistantPrefill.reset()
    }

    /// 聊天里的电力条（D16）点了 = `perform(.sheet(.power))` 经 `follow` 开 E2；别的弹层开着时 `follow` 不开（题 305 A）。
    @Test func followPowerSheetOpensThePowerSheetUnlessAnotherSheetIsOpen() throws {
        let w = try B1World()
        #expect(w.presenter.follow(.sheet(.power)))
        #expect(w.router.sheet == .power)

        let s = try B1World()
        s.router.present(.period)
        #expect(s.presenter.follow(.sheet(.power)) == false)
        #expect(s.router.sheet == .period)
    }

    @Test func followRespectsBusyAndIgnoresSayTargets() throws {
        let w = try B1World()
        #expect(w.presenter.follow(.say("9 月的呢")) == false)
        #expect(w.presenter.follow(.consent) == false)
        w.router.present(.power)
        #expect(w.presenter.follow(.route(.bills, channel: nil)) == false)
        #expect(w.router.path.isEmpty)
        #expect(w.router.sheet == .power)
    }
}
