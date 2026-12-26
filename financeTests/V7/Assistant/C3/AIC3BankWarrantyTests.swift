//
//  AIC3BankWarrantyTests.swift
//  financeTests · v7 AI 接口批 · C3：propose_iou / propose_vault / propose_warranty
//
//  例子 / 出错 / 不许做的（规格 §5.4 三节）：欠条与报销带去 37 / 48（开哪一档、金额填好），稿图 87 第二轮的回执卡；
//  金库的存 / 取 / 新目标带去 44 / 46，改目标 / 删目标是确认小票；保修全部带去 68（新登记从 67 一进来就弹空的 68）。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@MainActor
@Suite("AIC3 钱庄与保修", .v7Serial)
struct AIC3BankWarrantyTests {

    typealias IDs = MockupFixture.IDs

    // MARK: - 欠条

    @Test("稿图 87：「阿明把那 24 还我了」→ 37 主样子；按「收到了」→ 已收 · 阿明 还了 £24.00 · 在欠条的弹层上按的「收到了」· 钱庄欠我 …")
    func settleFull() async throws {
        let w = try AIC3World()
        let before = w.digest()
        let (result, turn) = await w.call(ProposeIOUTool(), ["action": "settle", "person": "阿明"], said: "阿明把那 24 还我了")
        let value = try #require(result.c3Value)
        #expect(value.c3Status == "awaiting_user")
        #expect(value["tap"]?.stringValue == "收到了 £24")
        #expect(w.router.path(for: .keeper).last == .iou(IDs.iouMing))
        #expect(AssistantPagePrefill.slot == .iou(id: IDs.iouMing, mode: .main))
        #expect(AIC3World.gostrip(turn)?.sub == "打开了 · 还没按「收到了 £24」· 点这儿回到那一页")
        #expect(w.digest() == before)
        let mode = AssistantPagePrefill.takeIOU(id: IDs.iouMing)?.mode
        #expect(mode == .main)

        let record = try IOUEngine.settle(IDs.iouMing, amount: 24, context: w.context)
        w.pageDone()
        let outcome = try #require(w.previews.outcome(value.c3PreviewID))
        #expect(outcome.status == .applied)
        #expect(outcome.fields["left"]?.doubleValue == 0)
        let stub = try #require(AIC3World.stubs(turn).last)
        #expect(stub.stamp == "已 收")
        #expect(stub.title == "阿明 还了 £24.00")
        let owed = IOUEngine.summary(currency: "GBP", context: w.context).owedToMe
        #expect(stub.sub == "\(STDates.hm(record.at)) · 在欠条的弹层上按的「收到了」· 钱庄欠我 \(STMoney.whole(owed, "GBP"))")
        #expect(stub.recordID == record.id)
    }

    @Test("收了一部分：37「收了一部分」那一档、金额填好；部分还款的回执里没有欠条 id 也认得（挂在它上面）")
    func settlePartial() async throws {
        let w = try AIC3World()
        let (result, turn) = await w.call(ProposeIOUTool(), ["action": "settle", "person": "小李", "amount": 50])
        let id = try #require(result.c3Value).c3PreviewID
        let sub = AIC3World.gostrip(turn)?.sub ?? ""
        #expect(sub.hasPrefix("填好了"))
        let p = try #require(AssistantPagePrefill.takeIOU(id: IDs.iouLi))
        #expect(p.mode == .partial)
        #expect(p.amount == 50)
        _ = try IOUEngine.settle(IDs.iouLi, amount: 50, context: w.context)
        w.pageDone()
        #expect(w.previews.outcome(id)?.status == .applied)
        #expect(w.previews.outcome(id)?.fields["left"]?.doubleValue == 150)
    }

    @Test("欠条的拒绝：多还 / 结清了的再还 / 改得比已还的少 / 改成一样 / 没给对象 / 名字对不上 → 不摆")
    func iouRefusals() async throws {
        let w = try AIC3World()
        let before = w.digest()
        let cases: [(AssistantJSON, AssistantToolErrorCode)] = [
            (["action": "settle", "person": "阿明", "amount": 30], .invalid),
            (["action": "settle", "person": "Sam"], .invalid),
            (["action": "edit_amount", "person": "小王", "amount": 100], .invalid),
            (["action": "edit_amount", "person": "小李", "amount": 200], .invalid),
            (["action": "edit_amount", "person": "小李"], .invalid),
            (["action": "settle"], .invalid),
            (["action": "settle", "person": "路人甲"], .notFound),
            (["action": "claim_paid", "person": "阿明"], .notFound),
            (["action": "claim_paid", "id": .string(IDs.claimUber.uuidString), "amount": 50], .invalid),
        ]
        for (input, code) in cases {
            let (result, turn) = await w.call(ProposeIOUTool(), input)
            #expect(result.c3Code == code, "\(input.rendered())")
            #expect(turn.blocks.isEmpty)
        }
        #expect(w.previews.pendingIDs.isEmpty)
        #expect(w.digest() == before)
    }

    @Test("改金额 / 删掉：37 直接摆那一档")
    func editAndDeleteModes() async throws {
        let w = try AIC3World()
        _ = await w.call(ProposeIOUTool(), ["action": "edit_amount", "person": "小李", "amount": 180])
        let edit = try #require(AssistantPagePrefill.takeIOU(id: IDs.iouLi))
        #expect(edit.mode == .edit)
        #expect(edit.amount == 180)
        w.router.setPath([], for: .keeper)
        _ = await w.call(ProposeIOUTool(), ["action": "delete", "person": "小李"])
        #expect(AssistantPagePrefill.takeIOU(id: IDs.iouLi)?.mode == .delete)
    }

    @Test("报销到账少于垫付：48 实收填好；dry_run 给 back_to_shop；按「就收」→ applied + back_to_shop")
    func claimPaidShort() async throws {
        let w = try AIC3World()
        let (dry, _) = await w.call(ProposeIOUTool(), ["action": "claim_paid", "id": .string(IDs.claimUber.uuidString), "amount": 32, "dry_run": true])
        #expect(dry.c3Value?["back_to_shop"]?.doubleValue == 6)
        #expect(w.router.path(for: .keeper).isEmpty)
        let (result, _) = await w.call(ProposeIOUTool(), ["action": "claim_paid", "id": .string(IDs.claimUber.uuidString), "amount": 32])
        let id = try #require(result.c3Value).c3PreviewID
        #expect(w.router.path(for: .keeper).last == .claim(IDs.claimUber))
        let p = try #require(AssistantPagePrefill.takeClaim(id: IDs.claimUber))
        #expect(p.drop == false)
        #expect(p.received == 32)
        _ = try IOUEngine.claimPaid(IDs.claimUber, received: 32, context: w.context)
        w.pageDone()
        let outcome = try #require(w.previews.outcome(id))
        #expect(outcome.status == .applied)
        #expect(outcome.fields["back_to_shop"]?.doubleValue == 6)
        #expect(outcome.json(previewID: id).renderedCount <= AssistantToolName.proposeIOU.maxResultChars)
    }

    @Test("不报了：48 直接摆「不报了？」；已到账的报销不能再不报")
    func claimDropped() async throws {
        let w = try AIC3World()
        _ = await w.call(ProposeIOUTool(), ["action": "claim_dropped", "person": "Uber"])
        #expect(AssistantPagePrefill.takeClaim(id: IDs.claimUber)?.drop == true)
        _ = try IOUEngine.claimPaid(IDs.claimUber, received: nil, context: w.context)
        w.router.setPath([], for: .keeper)
        #expect(await w.call(ProposeIOUTool(), ["action": "claim_dropped", "person": "Uber"]).result.c3Code == .invalid)
    }

    // MARK: - 金库

    @Test("往旅行基金存 200：44 选好目标、金额填好；按「就存」→ applied + goal{saved, left}；取得比存的多 → invalid")
    func vaultSave() async throws {
        let w = try AIC3World()
        let (result, _) = await w.call(ProposeVaultTool(), ["action": "save", "goal": "日本机票", "amount": 200])
        let id = try #require(result.c3Value).c3PreviewID
        #expect(w.router.sheet == .vaultSave(goalID: IDs.goalJapan, withdraw: false))
        #expect(AssistantPagePrefill.takeVault(goalID: IDs.goalJapan, withdraw: true) == nil)
        #expect(AssistantPagePrefill.takeVault(goalID: IDs.goalJapan, withdraw: false) == 200)
        _ = try VaultEngine.save(goalID: IDs.goalJapan, amount: 200, context: w.context)
        w.pageDone()
        let outcome = try #require(w.previews.outcome(id))
        #expect(outcome.status == .applied)
        let goal = try #require(VaultEngine.goal(id: IDs.goalJapan, context: w.context))
        #expect(outcome.fields["goal"]?["saved"]?.doubleValue == VaultEngine.have(goal, context: w.context))
        w.router.dismissSheet()
        let have = VaultEngine.have(goal, context: w.context)
        #expect(await w.call(ProposeVaultTool(), ["action": "withdraw", "goal": "日本机票", "amount": .number(have + 1)]).result.c3Code == .invalid)
    }

    @Test("新目标：46 预填（名字 / 金额 / 截止 / 自动存）；截止在过去 → invalid")
    func vaultAddGoal() async throws {
        let w = try AIC3World()
        let future = StreetClock.dayKey(StreetClock.now().addingTimeInterval(90 * 86_400))
        let (result, _) = await w.call(ProposeVaultTool(), ["action": "add_goal", "name": "换电脑", "target": 1500, "deadline": .string(future), "auto_save": 200])
        let id = try #require(result.c3Value).c3PreviewID
        #expect(w.router.sheet == .newGoal)
        let g = try #require(AssistantPagePrefill.takeGoal())
        #expect(g.name == "换电脑")
        #expect(g.target == 1500)
        #expect(g.autoSave == 200)
        _ = try VaultEngine.addGoal(name: "换电脑", target: 1500, context: w.context)
        w.pageDone()
        #expect(w.previews.outcome(id)?.status == .applied)
        w.router.dismissSheet()
        #expect(await w.call(ProposeVaultTool(), ["action": "add_goal", "name": "旧的", "deadline": "2020-01-01"]).result.c3Code == .invalid)
    }

    @Test("改目标：确认小票印改了的格；按「好」→ 改了（掌柜做的）；改币种 → invalid")
    func vaultEditGoal() async throws {
        let w = try AIC3World()
        #expect(await w.call(ProposeVaultTool(), ["action": "edit_goal", "goal": "日本机票", "currency": "JPY"]).result.c3Code == .invalid)
        #expect(await w.call(ProposeVaultTool(), ["action": "edit_goal", "goal": "日本机票", "target": 1200]).result.c3Code == .invalid)
        let before = w.digest()
        let (task, turn) = await w.start(ProposeVaultTool(), ["action": "edit_goal", "goal": "日本机票", "target": 1500])
        let card = try #require(AIC3World.confirmCard(turn))
        #expect(card.lines.first?.value == "£1,200 → £1,500")
        #expect(w.digest() == before)
        w.previews.approve(card.previewID)
        let value = try #require(await task.value.c3Value)
        #expect(value.c3Status == "applied")
        #expect(value["goal"]?["target"]?.doubleValue == 1500)
        #expect(w.record(value)?.changeActor == .keeper)
    }

    @Test("删目标：删除类确认小票（橙）、印存着的钱留着；按「好 · 删掉」→ 目标没了、存取小票一张不动")
    func vaultDeleteGoal() async throws {
        let w = try AIC3World()
        let deposits = VaultEngine.deposits(goalID: IDs.goalJapan, context: w.context).count
        let (task, turn) = await w.start(ProposeVaultTool(), ["action": "delete_goal", "goal": "日本机票"])
        let card = try #require(AIC3World.confirmCard(turn))
        #expect(card.tone == .destructive)
        #expect(card.okTitle == KeeperChatCopy.okDelete("zh-Hans"))
        w.previews.approve(card.previewID)
        #expect(await task.value.c3Value?.c3Status == "applied")
        #expect(VaultEngine.goal(id: IDs.goalJapan, context: w.context) == nil)
        #expect(VaultEngine.deposits(goalID: IDs.goalJapan, context: w.context).count == deposits)
    }

    // MARK: - 保修

    @Test("登记旧冰箱保到 2028-03-31：67 + 一进来就弹空的 68、草稿预填；按「登记」→ applied + item")
    func warrantyAdd() async throws {
        let w = try AIC3World()
        let (result, turn) = await w.call(ProposeWarrantyTool(), ["action": "add", "name": "冰箱", "until": "2028-03-31"], said: "登记一下旧冰箱，保到 2028 年 3 月")
        let value = try #require(result.c3Value)
        #expect(value["tap"]?.stringValue == "登记")
        #expect(w.router.path(for: .keeper).last == .warranties)
        #expect(StickerMockupState.openWarrantySheet == .new)
        #expect(AIC3World.gostrip(turn)?.title == "登记保修 · 冰箱")
        #expect(AssistantPagePrefill.takeWarranty(itemID: IDs.warrantySony) == nil)
        let pre = try #require(AssistantPagePrefill.takeWarranty(itemID: nil))
        let draft = AssistantPagePrefill.apply(try #require(pre.fields), to: WarrantyDraft.blank())
        #expect(draft.name == "冰箱")
        #expect(StreetClock.dayKey(draft.until) == "2028-03-31")
        _ = try StickerEngine.addWarranty(name: "冰箱", boughtOn: StreetClock.now(), until: draft.until, context: w.context)
        w.pageDone()
        let outcome = try #require(w.previews.outcome(value.c3PreviewID))
        #expect(outcome.status == .applied)
        #expect(outcome.fields["item"]?["until"]?.stringValue == "2028-03-31")
    }

    @Test("保修期：不给 = 界面的 1 年；until 和 years 同时给 / 到期早于购买 / years 不在 1·2·3·5 → invalid")
    func warrantyYears() async throws {
        let w = try AIC3World()
        let (dry, _) = await w.call(ProposeWarrantyTool(), ["action": "add", "name": "吸尘器", "bought_on": "2026-01-10", "dry_run": true])
        let untilLine = dry.c3Value?["effects"]?.arrayValue?.last?.stringValue ?? ""
        let expected = STDates.md(StickerEngine.defaultWarrantyUntil(boughtOn: try #require(StreetClock.date(fromDayKey: "2026-01-10")).addingTimeInterval(12 * 3600)))
        #expect(untilLine.contains(expected))
        for input: AssistantJSON in [["action": "add", "name": "x", "until": "2028-01-01", "years": 2],
                                     ["action": "add", "name": "x", "bought_on": "2026-01-10", "until": "2025-01-01"],
                                     ["action": "add", "name": "x", "years": 4],
                                     ["action": "edit", "item": "电饭煲", "price": 100]] {
            #expect(await w.call(ProposeWarrantyTool(), input).result.c3Code == .invalid, "\(input.rendered())")
        }
        #expect(w.previews.pendingIDs.isEmpty)
    }

    @Test("删一件：68 一进来就摆「删掉」的确认；收起已收起的 / 放回过了保的 → invalid")
    func warrantyDeleteAndArchive() async throws {
        let w = try AIC3World()
        let (result, _) = await w.call(ProposeWarrantyTool(), ["action": "delete", "item": "电饭煲"])
        #expect(result.c3Value?["tap"]?.stringValue == "删掉")
        #expect(w.router.path(for: .keeper).last == .warranty(IDs.warrantyRiceCooker))
        #expect(AssistantPagePrefill.takeWarranty(itemID: IDs.warrantyRiceCooker)?.delete == true)
        w.router.setPath([], for: .keeper)
        #expect(await w.call(ProposeWarrantyTool(), ["action": "archive", "item": "旧手机"]).result.c3Code == .invalid)
        #expect(await w.call(ProposeWarrantyTool(), ["action": "unarchive", "item": "旧手机"]).result.c3Code == .invalid)
    }

    @Test("收起来：只有这一件真的进了「过保的」才算办成（在弹层上改了别的格不算）")
    func warrantyArchiveWaitsForTheRightWrite() async throws {
        let w = try AIC3World()
        let (result, _) = await w.call(ProposeWarrantyTool(), ["action": "archive", "item": "电饭煲"])
        let id = try #require(result.c3Value).c3PreviewID
        let item = try #require(StickerEngine.warranty(id: IDs.warrantyRiceCooker, context: w.context))
        _ = try StickerEngine.updateWarranty(item, serialNumber: .set("SN-1"), context: w.context)
        w.pageDone()
        #expect(w.previews.outcome(id) == nil)
        _ = try StickerEngine.archiveWarranty(item, context: w.context)
        w.pageDone()
        #expect(w.previews.outcome(id)?.status == .applied)
    }
}
