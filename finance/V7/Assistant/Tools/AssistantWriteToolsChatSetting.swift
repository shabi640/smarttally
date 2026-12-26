//
//  AssistantWriteToolsChatSetting.swift
//  finance · v7 AI 接口批 · propose_setting：改一项设置（单元 C2；规格 §5.4 `propose_setting` 2275–2332；稿图 92 第二张）
//
//  · 只认六项：billing_day · home_currency · close_reminder · location_on_receipts · late_entry_stamps · board_weekly。
//    （规格 `interfaces.json` 里还列着 `sound`；1.1 起音效开关没了，工具定义的枚举去掉它，见 `scripts/v7/ai/build-tools.py` 的 `OVERRIDES`；
//    模型要是还传 `sound`，走下面 `unknownKey` 的通用那一路 = `invalid`「key 的取值不对。」。）
//  · ⛔⛔ 「掌柜联网」（联网同意，`AssistantConsentStore`）**不是**一项能经接口改的设置：那必须是用户自己在同意卡或设置页上按的
//    （RULINGS A7、苹果审核 5.1.2(i)）。这里没有任何一行写 `AssistantConsentStore`；模型拿联网那几种叫法来要，回 `unsupported`
//    （`AIC2SettingTests.consentCanNeverBeChangedThroughTheTool` 钉着）。
//  · 四个开关：确认小票（`tone: .irreversible`，页眉橙字「撤销不了」+ 橙线「开关不进回执，撤销不了…」），按「好」才写
//    `SettingsToggle.set`（与设置页那颗开关同一个函数）；打开收摊提醒顺手要通知权限（同设置页；只有用户能点「允许」）。
//  · 结账日 / 主币种：⛔ 不在聊天里直接写。预选好放进预填槽（契约 §2.10），开现有的弹层（62 结账日 / 主币种弹层），会话流留一条去处条，
//    工具**立刻**回 `awaiting_user`（契约 §2.12 第 4 步）。用户在弹层上按了保存 → 弹层调 `AssistantSettingSheets.saved…` → 预览了结
//    （值与预选的不同 = `edited_applied`）→ 结果进 `drainEvents`。手上有活（开着弹层 / 进店页填到一半）回 `busy`，不跳。
//  · v7 砍掉的设置（语言、App 锁、金额模糊、≈、行密度…）回 `unsupported`「v7 没有这个设置」。
//

import Foundation
import SwiftData

/// 认的六项（rawValue = 入参 `key` 的取值）。
enum AssistantSettingKey: String, CaseIterable, Sendable {
    case billingDay = "billing_day"
    case homeCurrency = "home_currency"
    case closeReminder = "close_reminder"
    case locationOnReceipts = "location_on_receipts"
    case lateEntryStamps = "late_entry_stamps"
    case boardWeekly = "board_weekly"

    /// 四个开关对应设置页的那一颗（结账日 / 主币种 = nil）。
    var toggle: SettingsToggle? {
        switch self {
        case .closeReminder: return .closeReminder
        case .locationOnReceipts: return .location
        case .lateEntryStamps: return .lateStamps
        case .boardWeekly: return .boardWeekly
        case .billingDay, .homeCurrency: return nil
        }
    }

    /// 联网同意的各种叫法：一律 `unsupported`（用户自己按，见文件头）。
    static let consentLike = ["consent", "cloud", "online", "network", "internet", "anthropic", "claude", "联网", "云"]
    /// v7 砍掉的设置（`KeeperRules.cutCapabilities` 那一组的说法）：`unsupported`「v7 没有这个设置」。
    static let cutLike = ["language", "app_language", "app_lock", "lock", "face_id", "amount_blur", "blur", "approx", "approx_symbol",
                          "row_density", "density", "module", "modules", "wallet", "wallet_receipt", "review", "diagnostics",
                          "concept_card", "widget_bars", "tally"]
}

@MainActor
struct ProposeSettingTool: AssistantTool {
    let name = AssistantToolName.proposeSetting

    func call(_ input: AssistantJSON, _ ctx: AssistantToolContext) async -> AssistantToolResult {
        let lang = ctx.lang
        typealias C = AssistantWriteToolsChatCopy
        let key: AssistantSettingKey
        let dryRun: Bool
        do {
            guard input.objectValue != nil else { throw AssistantReceiptInput.invalid(C.notObject(lang)) }
            dryRun = try AssistantWriteToolsChat.dryRun(input, lang: lang)
            guard let raw = input["key"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) else {
                throw AssistantReceiptInput.invalid(C.missing("key", lang))
            }
            guard let k = AssistantSettingKey(rawValue: raw) else { throw ProposeSettingTool.unknownKey(raw, lang) }
            key = k
            guard input["value"] != nil else { throw AssistantReceiptInput.invalid(C.missing("value", lang)) }
        } catch let error as AssistantToolError {
            return .failed(error)
        } catch {
            return .failed(AssistantToolError(.invalid, AssistantPreviewCopy.notWritten(lang)))
        }
        let value = input["value"] ?? .null
        switch key {
        case .billingDay:
            guard let n = value.doubleValue, n == n.rounded(), StreetSettings.validBillingDays.contains(Int(n)) else {
                return .failed(AssistantToolError(.invalid, C.settingBadValue(key.rawValue, lang)))
            }
            return billingDay(Int(n), dryRun: dryRun, ctx: ctx)
        case .homeCurrency:
            guard let s = value.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(), s.count == 3,
                  DraftAudit.isKnownCurrencyCode(s) else {
                return .failed(AssistantToolError(.invalid, C.settingBadValue(key.rawValue, lang)))
            }
            return homeCurrency(s, dryRun: dryRun, ctx: ctx)
        default:
            guard let on = value.boolValue, let toggle = key.toggle else {
                return .failed(AssistantToolError(.invalid, C.settingBadValue(key.rawValue, lang)))
            }
            return await self.toggle(key, toggle, on: on, dryRun: dryRun, ctx: ctx)
        }
    }

    /// 不在六项里的 key：联网同意的叫法、v7 砍掉的设置 → `unsupported`；其余（拼错的）→ `invalid`。
    static func unknownKey(_ raw: String, _ lang: String) -> AssistantToolError {
        let k = raw.lowercased()
        if AssistantSettingKey.consentLike.contains(where: { k.contains($0) }) {
            return AssistantToolError(.unsupported, AssistantWriteToolsChatCopy.consentUnsupported(lang))
        }
        if AssistantSettingKey.cutLike.contains(where: { k.contains($0) }) {
            return AssistantToolError(.unsupported, AssistantWriteToolsChatCopy.settingUnsupported(lang))
        }
        return AssistantToolError(.invalid, AssistantWriteToolsChatCopy.badEnum("key", lang))
    }

    // MARK: 四个开关（确认小票）

    private func toggle(_ key: AssistantSettingKey, _ toggle: SettingsToggle, on: Bool, dryRun: Bool, ctx: AssistantToolContext) async -> AssistantToolResult {
        let lang = ctx.lang
        let old = toggle.isOn
        guard old != on else { return .failed(AssistantToolError(.invalid, AssistantWriteToolsChatCopy.settingSame(lang))) }
        let card = AssistantWriteToolsChatCopy.toggleCard(key, on: on, lang)
        let changed: AssistantJSON = [key.rawValue: [.bool(old), .bool(on)]]
        if dryRun {
            return .ok(.compact([("dry_run", true), ("changed", changed),
                                 ("effects", .array(card.lines.prefix(4).map { .string("\($0.0) · \($0.1)") }))]))
        }
        let utterance = ctx.utterance
        let context = ctx.modelContext
        return await AssistantWriteToolsChat.confirm(name, ctx: ctx, target: ["key": .string(key.rawValue)], changed: changed, card: { id in
            KeeperConfirmCardModel(previewID: id, number: AssistantPreviewStore.number(id), title: card.title,
                                   said: AssistantWriteToolsReceiptCopy.said(utterance, lang),
                                   lines: card.lines.map { KeeperCardLine($0.0, $0.1) }, warn: card.warn, tone: .irreversible,
                                   okTitle: card.ok, okIcon: "check")
        }) { _, _ in
            // 摆着的时候用户在设置页自己拨过了 ⇒ 卡上的「从 A 到 B」已经不对，不硬写。
            guard toggle.isOn == old else {
                throw AssistantPreviewFailure(AssistantPreviewCopy.changedAfterPreview(lang), changedAfterPreview: true)
            }
            guard toggle.set(on, context: context) else { throw AssistantPreviewFailure(AssistantPreviewCopy.notWritten(lang)) }
            if toggle == .closeReminder, on { AssistantSettingSheets.askNotificationPermission(context) }
            let stub = AssistantPreviewStub(stamp: KeeperChatCopy.stampEdited(lang), title: card.title,
                                            sub: AssistantWriteToolsChatCopy.noHistory(lang))
            return AssistantPreviewOutcome(.applied, fields: ["changed": changed], recordID: nil, stub: stub)
        }
    }

    // MARK: 结账日 / 主币种（现有弹层，预选好）

    private func billingDay(_ day: Int, dryRun: Bool, ctx: AssistantToolContext) -> AssistantToolResult {
        let lang = ctx.lang
        let old = StreetSettings.billingDay
        guard PeriodEngine.normalizedBillingDay(day) != PeriodEngine.normalizedBillingDay(old) else {
            return .failed(AssistantToolError(.invalid, AssistantWriteToolsChatCopy.settingSame(lang)))
        }
        let changed: AssistantJSON = ["billing_day": [.number(Double(old)), .number(Double(day))]]
        if dryRun {
            let rows = PeriodEngine.affectedRows(byChangingBillingDayTo: day, lang: lang, context: ctx.modelContext)
                .prefix(6).map { "\($0.key) · \($0.value)" }
            return .ok(AssistantWriteToolsChat.fit({ lines in
                .compact([("dry_run", true), ("changed", changed), ("effects", .array(lines.map(AssistantJSON.string)))])
            }, lines: Array(rows), limit: name.maxResultChars))
        }
        return AssistantSettingSheets.open(.billingDay, tool: name, prefilled: .number(Double(day)), changed: changed,
                                           title: AssistantWriteToolsChatCopy.billingDayGo(day, lang),
                                           destination: .sheet(.period), ctx: ctx,
                                           beforeGo: { AssistantPrefill.billingDay = day }) { _, record in
            let new = StreetSettings.billingDay
            guard new != old else { throw AssistantPreviewFailure(AssistantWriteToolsChatCopy.settingNotChanged(lang)) }
            let id = record ?? AssistantSettingSheets.latestRecord(kind: .setBillingDay, context: ctx.modelContext)
            var fields: [String: AssistantJSON] = ["changed": ["billing_day": [.number(Double(old)), .number(Double(new))]]]
            if let id { fields["record_id"] = .string(AssistantShortID.record(id)) }
            let stub = AssistantPreviewStub(stamp: KeeperChatCopy.stampEdited(lang),
                                            title: AssistantWriteToolsChatCopy.billingDayRecordTitle(old: old, new: new, lang),
                                            sub: AssistantWriteToolsChatCopy.byKeeper(lang))
            return AssistantPreviewOutcome(.applied, fields: fields, recordID: id, stub: stub)
        }
    }

    private func homeCurrency(_ code: String, dryRun: Bool, ctx: AssistantToolContext) -> AssistantToolResult {
        let lang = ctx.lang
        let old = StreetSettings.homeCurrency.uppercased()
        guard code != old else { return .failed(AssistantToolError(.invalid, AssistantWriteToolsChatCopy.settingSame(lang))) }
        let changed: AssistantJSON = ["home_currency": [.string(old), .string(code)]]
        if dryRun {
            let power = PowerEngine.currentPlan(context: ctx.modelContext)?.currencyCode
            let lines = AssistantWriteToolsChatCopy.homeCurrencyEffects(code: code, powerCurrency: power, lang)
            return .ok(AssistantWriteToolsChat.fit({ lines in
                .compact([("dry_run", true), ("changed", changed), ("effects", .array(lines.map(AssistantJSON.string)))])
            }, lines: lines, limit: name.maxResultChars))
        }
        return AssistantSettingSheets.open(.homeCurrency, tool: name, prefilled: .string(code), changed: changed,
                                           title: AssistantWriteToolsChatCopy.homeCurrencyGo(code, lang),
                                           destination: .route(.settings, channel: .keeper), ctx: ctx,
                                           beforeGo: { AssistantPrefill.homeCurrency = code }) { _, _ in
            let new = StreetSettings.homeCurrency.uppercased()
            guard new != old else { throw AssistantPreviewFailure(AssistantWriteToolsChatCopy.settingNotChanged(lang)) }
            let stub = AssistantPreviewStub(stamp: KeeperChatCopy.stampEdited(lang),
                                            title: AssistantWriteToolsChatCopy.homeCurrencyTitle(old: old, new: new, lang),
                                            sub: AssistantWriteToolsChatCopy.noHistory(lang))
            return AssistantPreviewOutcome(.applied, fields: ["changed": ["home_currency": [.string(old), .string(new)]]], recordID: nil, stub: stub)
        }
    }
}

// MARK: - 弹层那一头：预选、跳过去、保存后报回来

/// 结账日 / 主币种两张弹层与预览存储之间的交接（C2 自己的，⛔ 不改 `AssistantPrefill` 的形状）。
/// 弹层保存成功后调 `billingDaySaved` / `homeCurrencySaved`：对上还摆着的那个预览就了结它（值与预选的不同 ⇒ 带 `final` ⇒ `edited_applied`）。
/// C3 的回执监听（契约 §2.12 末段）也可能先一步按 `setBillingDay` 回执了结同一个预览：存储「同一个 id 只生效一次」，两头谁先都一样。
@MainActor
enum AssistantSettingSheets {

    struct Pending {
        let previewID: String
        let prefilled: AssistantJSON
        let previews: AssistantPreviewStore
        /// 弹层报回来的那条回执（结账日写可撤销回执；主币种不写）。`apply` 闭包读同一个盒子。
        let record: RecordBox
    }

    final class RecordBox { var id: UUID? }

    /// 还摆着的两个（每项最多一个：新的一次顶掉旧的）。
    static var pending: [AssistantSettingKey: Pending] = [:]

    /// 要通知权限（打开收摊提醒时；同设置页那颗开关）。单测换成什么都不做。
    static var requestNotifications: @MainActor () async -> Bool = { await NotificationEngine.requestAuthorization() }

    static func askNotificationPermission(_ context: ModelContext) {
        Task { @MainActor in
            if await requestNotifications() {
                StreetEvents.post(.settingsChanged(key: SettingsToggle.closeReminder.storageKey), context: context)
            }
        }
    }

    /// 登记一个用手动弹层办的预览、放预填槽、跳过去、留去处条，立刻回 `awaiting_user`。
    /// 没有路由 `unavailable`；手上有活 `busy`（会话流留一行「等着」，⛔ 不放槽）。
    static func open(_ key: AssistantSettingKey, tool: AssistantToolName, prefilled: AssistantJSON, changed: AssistantJSON,
                     title: String, destination: KeeperLinkTarget, ctx: AssistantToolContext, beforeGo: () -> Void,
                     apply: @escaping @MainActor (_ final: AssistantJSON?, _ recordID: UUID?) throws -> AssistantPreviewOutcome) -> AssistantToolResult {
        let lang = ctx.lang
        let presenter = ctx.services.presenter
        guard let router = presenter.router else {
            return .failed(AssistantToolError(.unavailable, AssistantPresentCopy.noRouter(lang)))
        }
        if presenter.isBusy {
            ctx.turn?.add(.stub(KeeperStubModel(stamp: KeeperChatCopy.stampWaiting(lang), title: title,
                                                sub: KeeperChatCopy.sheetOpenNotInterrupting(lang), style: .off)))
            return .failed(AssistantToolError(.busy, KeeperChatCopy.busy(lang)))
        }
        let previews = ctx.services.previews
        let box = RecordBox()
        let id = previews.register(tool: tool, surface: .page, target: ["key": .string(key.rawValue)], changed: changed,
                                   now: ctx.now, turn: ctx.turn, lang: lang) { final in
            try apply(final, box.id)
        }
        if key == .billingDay { previews.expect(id, AssistantPreviewExpectation(kinds: [.setBillingDay])) }
        pending[key] = Pending(previewID: id, prefilled: prefilled, previews: previews, record: box)
        beforeGo()
        // 预填槽跟着预览走（FX-B · R1-7）：预览了结（弹层存了 / 过期 / 被了结）时，槽还是这一次放的就一起清掉 ——
        // 不然弹层没开出来的那一次（设置页已经在栈顶）槽会一直留着，几天后用户自己进设置页，主币种弹层会带着模型旧提议自己弹出来。
        // 同一格被后来的一次顶掉了（`pending[key]` 已经是别的预览）就不动，留给新的那一次。
        previews.onSettle(id) {
            guard pending[key]?.previewID == id else { return }
            pending[key] = nil
            clearSlot(key)
        }
        switch destination {
        case .sheet(let sheet):
            router.present(sheet)
        case .route(let route, let channel):
            if let channel { router.go(channel) }
            if router.path.last != route { router.push(route) }
        default:
            break
        }
        ctx.turn?.add(.gostrip(KeeperGoStripModel(title: title, sub: KeeperChatCopy.alreadyTookYou(lang), target: destination)))
        return .ok(AssistantPreviewOutcome(.awaitingUser).json(previewID: id))
    }

    /// 结账日弹层（62）保存成功之后。
    static func billingDaySaved(_ day: Int, record: ChangeRecord?) {
        saved(.billingDay, value: .number(Double(day)), recordID: record?.id)
    }

    /// 主币种弹层保存之后（值真的变了才调）。
    static func homeCurrencySaved(_ code: String) {
        saved(.homeCurrency, value: .string(code.uppercased()), recordID: nil)
    }

    private static func saved(_ key: AssistantSettingKey, value: AssistantJSON, recordID: UUID?) {
        guard let entry = pending[key] else { return }
        entry.record.id = recordID
        let previews = entry.previews
        if previews.outcome(entry.previewID) == nil {
            // 值与预选的一样 = 照卡上那样办成（applied）；用户在弹层上改了 = 带最终值（edited_applied）。
            let final: AssistantJSON? = value == entry.prefilled ? nil : [key.rawValue: value]
            previews.resolve(entry.previewID, .approve, final: final, now: previews.clock())
        }
        pending[key] = nil
    }

    /// 最近一条这一类的回执（C3 的监听带着 `final.record_id` 来了结时，或弹层没报回执时兜底）。
    static func latestRecord(kind: ChangeKind, context: ModelContext) -> UUID? {
        records(kind: kind, context: context).first { $0.undoneAt == nil }?.id
    }

    /// 这一类的全部回执，新的在前（按种类查，⛔ 不从「最近 N 条」里翻：夹具 / 别的入口记的回执多了会把刚记的那条挤出去）。
    static func records(kind: ChangeKind, context: ModelContext) -> [ChangeRecord] {
        let raw = kind.rawValue
        let descriptor = FetchDescriptor<ChangeRecord>(predicate: #Predicate { $0.kind == raw },
                                                       sortBy: [SortDescriptor(\.at, order: .reverse)])
        return (try? context.fetch(descriptor)) ?? []
    }

    /// 清掉这一格的预填槽（`AssistantPrefill` 里 C2 写的那两格）。
    private static func clearSlot(_ key: AssistantSettingKey) {
        switch key {
        case .billingDay: AssistantPrefill.billingDay = nil
        case .homeCurrency: AssistantPrefill.homeCurrency = nil
        default: break
        }
    }

    /// 单测：清掉。
    static func reset() { pending = [:] }
}
