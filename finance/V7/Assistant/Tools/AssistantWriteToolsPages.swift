//
//  AssistantWriteToolsPages.swift
//  finance · v7 AI 接口批 · 写入预览：用现有页面 / 弹层办的五个（单元 C3；规格 §5.4、§6，契约 §2.8 / §2.10 / §2.12）
//
//  propose_bill · propose_iou（P1）/ propose_shop · propose_vault · propose_warranty（P2）
//  每个接口按动作分两条路（契约 §2.12「哪种预览摆在哪」）：
//  · **带去现有页面办**（开店、改名、合并、关店、加改账单、跳过、删账单、单张欠条、报销、存取金库、新目标、保修）：
//    校验 → 放预填槽 → 跳过去（守 §2.8 的 busy 规矩）→ 会话流留一条去处条（稿图 87 第一轮）→ **立刻**回 `awaiting_user`；
//    用户在那一页按了保存，页面自己落库、自己记回执；`AssistantPageWatch` 看见对得上的新回执（是「你」按的；新建类还要
//    交接条已经被那一页取走、回执记在取走之后 —— FX-B · R1-5），把预览了结成 `applied`、
//    往那一轮追加一行回执卡（稿图 87 第二轮），结果进 `drainEvents()`，下一次请求带给模型。⛔ 不改任何一张页面的保存逻辑。
//  · **画在聊天里的确认小票**（账单的打这张 / 停 / 再开、店的再开、金库的改目标 / 删目标：这几样 v7 没有专门的确认面）：
//    同 C1 的姿势，登记 → 确认小票 → `await wait` → 结果原样回给模型；按「好」才调带校验的引擎函数（actor `.keeper`）。
//  铁律：模型只能提议。预填槽只是把格子先填好；用户不在页面上按保存 / 不在卡上按「好」，库一个字节都不变。
//
//  本文件：注册表的数组、「带去现有页面办」那一条路的共用件（`AssistantPageHandoff`）、两条路共用的入参与结果小件。
//  各接口：`AssistantWriteToolsPagesBill.swift` · `…IOU.swift` · `…Shop.swift` · `…Vault.swift` · `…Warranty.swift`；
//  字：`…Copy.swift`；预填的交接条：`…Prefill.swift`；监听：`…Watch.swift`。
//

import Foundation
import SwiftData

@MainActor
enum AssistantWriteToolsPages {
    /// 过门（W3 · 清单 D1）：定义之外的键 ⇒ invalid（`AssistantWriteGate`）。
    static var tools: [any AssistantTool] {
        AssistantWriteGate.wrap([ProposeBillTool(), ProposeIOUTool(), ProposeShopTool(), ProposeVaultTool(), ProposeWarrantyTool()])
    }
}

// MARK: - 带去现有页面办

/// 一次「带去现有页面办」：去哪、预填什么、等哪一类回执、办成之后怎么报。各接口拼好交给 `run`。
@MainActor
struct AssistantPageHandoff {
    let tool: AssistantToolName
    /// 评测出口里记的对象与要改的（`/assistant/previews[]`）。
    let target: AssistantJSON
    let changed: AssistantJSON
    /// 去哪一页 / 哪张弹层。页面一律压在掌柜频道上（同 B1：用户按返回就回到聊天）。
    let destination: AssistantDestination
    /// 去处条的标题（「开新店 · 宠物」）。
    let title: String
    /// 页上要按的那颗钮（「开张」「收到了」）：去处条小字、返回里的 `tap`、回执卡小字都用它。
    let tap: String
    /// 回执卡小字里「在 X 上按的」那个 X（「欠条的弹层」/ "IOU sheet"）。
    let place: String
    /// 有没有真的填进格子（没有 = 只开页，去处条写「打开了」）。
    let prefilled: Bool
    /// 等哪一类回执（种类 + 对象 id 的粗判由存储做）。
    let expectation: AssistantPreviewExpectation
    /// 细判：这条回执是不是这次办成的（例：部分还款的回执里没有欠条 id，要看还款行挂在哪张欠条上）。
    let matches: @MainActor (ChangeRecord, ModelContext) -> Bool
    /// 放预填槽（确定要跳之后、真跳之前才放；busy 时不放）。
    let prefill: @MainActor () -> Void
    /// 办成之后：按那条回执拼返回给模型的格与回执卡那一行。⛔ 不写库。
    let report: @MainActor (ChangeRecord, ModelContext, String) -> AssistantPreviewOutcome
    /// 去处条小字另写（N5：还我欠的钱，稿图 95「填好了 £100 · 点这儿回到那张弹层」）；nil = `handoffSub` 那一句。
    var stripSub: String? = nil
    /// 去处条方块里的图标另给（N5：95 用 swap）；nil = `icon(tool)`。
    var stripIcon: String? = nil
    /// 新建类（新账单、新店、新目标、新保修件）：只认交接条被目标页面取走**之后**记下的回执（FX-B · R1-5）。
    /// 这几种的细判认不出对象（新东西登记时还没有 id），不加这一条，之后用户自己新建的任何一件同类东西都会被算成这次办成的。
    var requiresPageTake = false

    /// 跳过去、登记、开始监听，立刻回 `awaiting_user`。
    /// 没有路由（无界面入口）回 `unavailable`；手上有活（开着弹层 / 栈顶是进店页）回 `busy`，会话流里留一行「等着」（稿图 87 第三轮），⛔ 不放槽、不登记。
    func run(_ ctx: AssistantToolContext) -> AssistantToolResult {
        let lang = ctx.lang
        let presenter = ctx.services.presenter
        guard let router = presenter.router else {
            return .failed(AssistantToolError(.unavailable, AssistantWriteToolsPagesCopy.noRouter(lang)))
        }
        if presenter.isBusy {
            ctx.turn?.add(.stub(KeeperStubCopy.waiting(title: title, lang: lang)))
            return .failed(AssistantToolError(.busy, KeeperChatCopy.busy(lang)))
        }
        let previews = ctx.services.previews
        let report = self.report
        let context = ctx.modelContext
        let watch = AssistantPageWatch.shared
        let box = AssistantPageHandoff.IDBox()
        let id = previews.register(tool: tool, surface: .page, target: target, changed: changed, now: ctx.now,
                                   turn: ctx.turn, lang: lang) { _ in
            // 由监听在看见对得上的回执之后调（`resolve(id, .approve)`）；别的地方按下去没有那条回执 ⇒ 没办成，⛔ 不写。
            guard let recordID = watch.landed(box.id),
                  let record = HistoryEngine.record(id: recordID, context: context) else {
                throw AssistantPreviewFailure(AssistantWriteToolsPagesCopy.notDoneOnPage(lang))
            }
            return report(record, context, lang)
        }
        box.id = id
        previews.expect(id, expectation)
        prefill()
        let token = AssistantPagePrefill.stamp()
        watch.track(id, store: previews, context: context, since: ctx.now, matches: matches,
                    takenBy: requiresPageTake ? .some(token) : nil)
        AssistantPageHandoff.go(destination, router: router)
        if let link = destination.linkTarget {
            let strip = KeeperGoStripModel(title: title,
                                           sub: stripSub ?? AssistantWriteToolsPagesCopy.handoffSub(tap: tap, prefilled: prefilled, lang),
                                           icon: stripIcon ?? AssistantPageHandoff.icon(tool), target: link)
            ctx.turn?.add(.gostrip(strip))
            // FX-F · SD2：这次交接了结之后（页上办成 / 到期作废 / 别处了结成没办 —— 哪一种都经存储的 `finish` 跑这个钩子），小字不再说「还没按」，
            // 换成稿图 87 那种中性的「已带你去过 · 点这儿再去一次」—— 办成的那一行回执就在下面，两句不再打架。
            previews.onSettle(id) { strip.sub = KeeperChatCopy.alreadyTookYou(lang) }
            if prefilled {
                // 第四轮 W3 · 清单 D8 ②：去处条写着「填好了 · … · 点这儿回到那一页」，可预填只生效一次 —— 第一次开页就取走了，
                // 再点去处条进去是空的（合并页更糟：退回 App 推荐的那家，又是 A4 那种并错）。没了结之前再点它，先把同一份预填放回去。
                let prefill = self.prefill
                let stripID = strip.id
                AssistantPageHandoff.rearmers[stripID] = {
                    prefill()
                    _ = AssistantPagePrefill.stamp(reusing: token)
                }
                previews.onSettle(id) { AssistantPageHandoff.rearmers[stripID] = nil }
            }
        }
        return .ok(["preview_id": .string(id), "status": .string(AssistantPreviewStatus.awaitingUser.rawValue), "tap": .string(tap)])
    }

    /// 去处条 id → 「把那一次交接的预填重新放上」。交接了结（办成 / 过期 / 了结成没办）时摘掉。
    private static var rearmers: [UUID: @MainActor () -> Void] = [:]

    /// 用户再点一条还没了结的去处条：跳页之前先把那一次的预填重新放上，那一页再打开时仍是「填好了」的样子（W3 · 清单 D8 ②）。
    /// 「预填取一次即清」的规矩照旧（放上去的这一份，那一页取一次就清）；新建类沿用那一次的交接记号（监听认得出是这次办成的）。
    /// 了结了的、只开页没填格子的、不是这里留的去处条 ⇒ false，什么都不做。
    /// ⚠️ 要由去处条那颗钮在 `KeeperChatActions.perform` 之前调（`Screens/Keeper/Chat/KeeperPicksView.swift` 的 `KeeperGoStripView`，
    /// 不在 W3 名下 —— 接线写在 W3-NOTES「需要总控合并的共享改动」）。
    @discardableResult
    static func rearm(_ strip: KeeperGoStripModel) -> Bool {
        guard let rearm = rearmers[strip.id] else { return false }
        rearm()
        return true
    }

    /// 登记时还不知道预览 id，`apply` 闭包靠它回头认自己是哪一个。
    final class IDBox { var id = "" }

    /// 同 B1 `AssistantPresenter.go`（那边是 private）：只用 `go` + `push` / `present`，⛔ 不走深链（深链会收弹层、清栈）。
    static func go(_ destination: AssistantDestination, router: AppRouter) {
        switch destination {
        case .channel(let ch):
            router.go(ch)
        case .route(let route, let ch):
            router.go(ch)
            router.push(route)
        case .sheet(let sheet):
            router.present(sheet)
        case .onboarding:
            router.startOnboarding(at: .start)
        }
    }

    /// 去处条左边那个方块里的图标（稿图 87 开店用 store）。
    static func icon(_ tool: AssistantToolName) -> String {
        switch tool {
        case .proposeShop: return "store"
        case .proposeBill: return "repeat"
        case .proposeIOU: return "hand"
        case .proposeVault: return "pig"
        case .proposeWarranty: return "warranty"
        default: return "send"
        }
    }
}

// MARK: - 画在聊天里的确认小票（这几样 v7 没有专门的确认面）

/// 一张聊天里的确认小票：卡上的字 + 按了「好」做什么。各接口拼好交给 `run`。
@MainActor
struct AssistantChatConfirm {
    let tool: AssistantToolName
    let target: AssistantJSON
    let changed: AssistantJSON
    let title: String
    let lines: [KeeperCardLine]
    let warn: String?
    let tone: KeeperConfirmCardModel.Tone
    let okTitle: String
    let okIcon: String
    /// 按了「好」：先比对对象还是不是预览时那个样子（变了抛 `AssistantPreviewFailure(changedAfterPreview: true)`），再调带校验的引擎函数。
    let apply: @MainActor (_ now: Date) throws -> AssistantPreviewOutcome

    func run(_ ctx: AssistantToolContext) async -> AssistantToolResult {
        let previews = ctx.services.previews
        let apply = self.apply
        let fallbackNow = ctx.now
        let id = previews.register(tool: tool, surface: .chat, target: target, changed: changed, now: ctx.now,
                                   turn: ctx.turn, lang: ctx.lang) { [weak previews] _ in
            try apply(previews?.applyingAt ?? fallbackNow)
        }
        let card = KeeperConfirmCardModel(previewID: id, number: AssistantPreviewStore.number(id), title: title,
                                          said: AssistantWriteToolsReceiptCopy.said(ctx.utterance, ctx.lang),
                                          lines: lines, warn: warn, tone: tone, okTitle: okTitle, okIcon: okIcon)
        previews.attach(id, confirm: card)
        ctx.turn?.add(.confirm(card))
        let outcome = await previews.wait(id)
        return .ok(outcome.json(previewID: id))
    }
}

// MARK: - 共用小件

@MainActor
enum AssistantPagesInput {

    /// `action`：必填、要是字符串、在 `allowed` 里；否则 `invalid`。
    static func action(_ input: AssistantJSON, allowed: [String], lang: String) throws -> String {
        guard input.objectValue != nil else { throw AssistantReceiptInput.invalid(AssistantWriteToolsReceiptCopy.notObject(lang)) }
        guard let raw = input["action"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !raw.isEmpty else {
            throw AssistantReceiptInput.invalid(AssistantWriteToolsPagesCopy.needsAction(allowed, lang))
        }
        guard allowed.contains(raw) else { throw AssistantReceiptInput.invalid(AssistantWriteToolsPagesCopy.badAction(raw, allowed, lang)) }
        return raw
    }

    /// 可选的金额（> 0），按 `currency` 的最小单位取整，取整后是 0 ⇒ `invalid`（W3 · 清单 D2：原来 0.004 原样放进预填槽 / 落库）；没给 nil。
    static func amount(_ input: AssistantJSON, _ key: String = "amount", currency: String, lang: String) throws -> Double? {
        guard let value = input[key] else { return nil }
        return try AssistantReceiptInput.amount(value, currency: currency, lang: lang)
    }

    /// 必填的字符串（去掉首尾空白后不能空）。
    static func required(_ input: AssistantJSON, _ key: String, max: Int? = nil, lang: String) throws -> String {
        guard let text = try AssistantReceiptInput.string(input, key, max: max, lang: lang), !text.isEmpty else {
            throw AssistantReceiptInput.invalid(AssistantWriteToolsPagesCopy.needs(key, lang))
        }
        return text
    }

    /// 币种：三个字母、认得的（`DraftAudit.isKnownCurrencyCode`）→ 大写；没给 nil。
    static func currency(_ input: AssistantJSON, lang: String) throws -> String? {
        guard let raw = try AssistantReceiptInput.string(input, "currency", lang: lang), !raw.isEmpty else { return nil }
        let code = raw.uppercased()
        guard code.count == 3, DraftAudit.isKnownCurrencyCode(code) else {
            throw AssistantReceiptInput.invalid(AssistantWriteToolsPagesCopy.badCurrency(raw, lang))
        }
        return code
    }

    /// `YYYY-MM-DD` → 那一天本地的第一时刻；没给 nil。
    static func day(_ input: AssistantJSON, _ key: String, lang: String) throws -> Date? {
        guard let raw = try AssistantReceiptInput.string(input, key, lang: lang), !raw.isEmpty else { return nil }
        return try AssistantReceiptInput.day(raw, lang: lang)
    }

    /// 1…31 的整数（31 = 月底）；没给 nil。
    static func monthDay(_ input: AssistantJSON, lang: String) throws -> Int? {
        guard let value = input["day"] else { return nil }
        guard let n = value.doubleValue, n == n.rounded(), (1...31).contains(Int(n)) else {
            throw AssistantReceiptInput.invalid(AssistantWriteToolsPagesCopy.badDay(lang))
        }
        return Int(n)
    }

    /// `dry_run`。
    static func dryRun(_ input: AssistantJSON, lang: String) throws -> Bool {
        try AssistantReceiptInput.bool(input, "dry_run", lang: lang) ?? false
    }

    /// 店：按名字解析街上的一家（中 / 英 / 规范名都认）；钱庄不算一家店。找不到 `not_found` + ≤ 3 家候选。
    static func shop(_ name: String, ctx: AssistantToolContext) throws -> TransactionCategory {
        switch AssistantPageTargets.shop(name, ctx: ctx) {
        case .failure(let error): throw error
        case .success(let item):
            guard let shop = ShopsEngine.shop(id: item.id, context: ctx.modelContext) else {
                throw AssistantToolError(.notFound, AssistantPresentCopy.notFound(name, ctx.lang))
            }
            return shop
        }
    }

    /// 只回一句「会怎样」（`dry_run`）：`{dry_run: true, effects: [≤ 4 行]}` + 各接口自己的格。
    static func dryRunResult(_ lines: [KeeperCardLine], extra: [(String, AssistantJSON?)] = []) -> AssistantToolResult {
        let effects = lines.prefix(4).map { AssistantJSON.string($0.label.isEmpty ? $0.value : "\($0.label) · \($0.value)") }
        return .ok(.compact([("dry_run", true), ("effects", .array(Array(effects)))] + extra))
    }

    /// 回执卡小字：「14:32 · 在欠条的弹层上按的「收到了」· 钱庄欠我 £262」（英文「14:32 · on the IOU sheet · owed to me £262」，稿图 87）。
    static func pageSub(_ record: ChangeRecord, place: String, tap: String, fact: String?, lang: String) -> String {
        AssistantWriteToolsPagesCopy.dots([STDates.hm(record.at), AssistantWriteToolsPagesCopy.pressedOn(place, tap: tap, lang)] + [fact].compactMap { $0 })
    }

    /// 掌柜在聊天里办成的回执卡小字：「14:06 · 掌柜做的」（同 C1 撤销那一行）。
    static func keeperSub(_ now: Date, lang: String) -> String {
        "\(STDates.hm(now)) · \(AssistantWriteToolsPagesCopy.byKeeper(lang))"
    }

    /// 回执的标题（按语言）。
    static func title(_ record: ChangeRecord, lang: String) -> String { L(zh: record.titleZh, en: record.titleEn, lang) }
}
