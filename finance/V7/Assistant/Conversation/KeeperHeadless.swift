//
//  KeeperHeadless.swift
//  finance · v7 AI 接口批 · 不经界面的入口（单元 F5；契约 §2.14、RULINGS A9；规格 §8.1）
//
//  给一句话和「模拟用户怎么按」（按好 / 按算了 / 改一格再付款 / 不动），走与掌柜条**同一套**代码（`KeeperConversation`：
//  同意 → 大脑 → 掌柜引擎 → 工具循环 → 展示出口 / 预览存储），回最终答句 + 评测状态快照（`eval.snapshot()`）。
//  ⚠️ 不起界面：会话流、服务、路由各建一份新的（路由是一个不挂界面的 `AppRouter()`，展示出口要它才能「跳页面」，B1-NOTES ⑥-4）；
//     ⛔ 不碰 `KeeperChat.shared` / `AssistantServices.shared`、⛔ 不读写用户的联网同意（这里的同意是参数）。
//  ⚠️ 它只是一个 Swift 函数：⛔ 不做成深链或启动参数（那会是一个能从外面触发写库的口子）。评测台怎么调它不归这一批。
//  写库只发生在「怎么按」= 按好 / 改一格再付款 的时候，与用户在卡上按下去走的是同一个 `approve` / 进店页付款回报。
//
//  第四轮 W9（审查清单 F1）：整个文件只在 DEBUG 构建里（照 `AssistantDebugScript.swift` 的开关方式；App 里没有任何地方调它，
//  调用方全在单测 target）。这里的 `run` 只办一句、一种按法，保留给现有单测；评测用的多步入口在 `KeeperHeadlessSession.swift`，
//  读任务文件的驱动在 `KeeperHeadlessEval.swift`（同样只在 DEBUG 里）。
//

#if DEBUG

import Foundation
import SwiftData

@MainActor
enum KeeperHeadless {

    /// 模拟用户怎么按这一轮摆出来的草稿卡 / 确认小票。
    enum Tap: Equatable, Sendable {
        /// 按「好 / 付款」。
        case approve
        /// 按「算了」。
        case decline
        /// 草稿卡点「改一下」去进店页、把金额改成这个数再付款（`edited_applied`）；确认小票上 = 不动。
        case editAmountThenPay(Double)
        /// 不动（工具循环那一步立刻回 `awaiting_user`，不真等 4 分钟）。
        case none
    }

    /// 一次跑完的结果。
    struct Result {
        /// 这一轮掌柜最后说的那句（nil = 只有卡）。
        let say: String?
        /// 这一轮的块，按先后（`draft` / `confirm` / `answer` / `picks` …，同 `KeeperChatBlock` 的档名）。
        let blocks: [String]
        /// 预览的最后状态（预览 id → `status`）。
        let previews: [String: AssistantPreviewStatus]
        /// `{"assistant": {"presented": […], "previews": […], "tool_result_chars": n, "model_calls": n}}`（规格 §8.1）。
        let snapshot: AssistantJSON
        /// 这一轮本身（要细看卡上的字时用）。
        let turn: KeeperChatTurn
    }

    /// 跑一句。
    /// - Parameters:
    ///   - consent: 这一次当作用户怎么答的联网同意（默认同意 = 云端）；`.undecided` 会停在同意卡上。
    ///   - subscribed: 这一次当作订没订着（第三轮 S1：同意了且订着才走云端；默认订着，同 `consent` 的默认）。
    ///     ⛔ 只定这一趟会话编排读到的值，不碰 App 里那一份订阅；真的传输（`RelayTransport`）自己还有一道闸。
    ///   - onDeviceReady: 当作手机有没有 Apple 智能（不同意时决定端侧 / 只有规则）。
    ///   - transport: 云端那一半的传输（`ScriptedAssistantTransport` 或评测台的真传输）。
    ///   - cloudModel: 云端抽取那一跳（默认 `ClaudeKeeperModel(transport:)`，接上面那个传输；单测可以换成钉死第一跳的替身）。
    ///   - deviceModel: 端侧那一半的模型（默认 `LiveKeeperModel`；单测给规则模型）。
    ///   - lastReceiptID: 「刚才那笔」指哪一张（nil = 照 App 里最近写下的那张）。
    static func run(_ utterance: String, tap: Tap = .none, consent: AssistantConsent = .granted, subscribed: Bool = true,
                    onDeviceReady: Bool = false,
                    transport: any AssistantTransport, cloudModel: (any KeeperCloudModelPort)? = nil,
                    deviceModel: KeeperModelPort? = nil, actions: KeeperActions? = nil,
                    registry: AssistantToolRegistry? = nil, context: ModelContext, now: Date, lang: String,
                    lastReceiptID: UUID? = nil) async -> Result {
        let chat = KeeperChat()
        let services = AssistantServices()
        let router = AppRouter(channel: .keeper)
        services.presenter.router = router
        services.presenter.chat = chat
        services.previews.clock = { now }
        services.previews.timer = { _, _ in }           // 不真睡：等的那一步怎么了结由 `tap` 决定
        let conversation = KeeperConversation(chat: chat, services: services, transport: transport, cloudModel: cloudModel,
                                              deviceModel: deviceModel,
                                              actions: actions, registry: registry, clock: { now }, lang: { lang },
                                              onDeviceReady: { onDeviceReady })
        conversation.consentReader = { consent }
        conversation.consentWriter = { _, _ in }
        conversation.entitledReader = { subscribed }
        conversation.paywall = { _, completion in completion(subscribed) }      // 无界面：没有订阅页可摆
        conversation.feedback = false
        if let lastReceiptID {
            conversation.cloudEngine.lastReceiptID = lastReceiptID
            conversation.deviceEngine.lastReceiptID = lastReceiptID
        }
        let tapped = Tapped()
        let press: @MainActor (String) -> Void = { id in
            guard tapped.ids.insert(id).inserted else { return }
            tapCard(id, tap, conversation: conversation, services: services, context: context, now: now)
        }
        // 工具调用停在卡上：在下一拍按（⛔ 不在预览存储的 `wait` 里面同步了结）。
        conversation.onParked = { id in Task { @MainActor in press(id) } }
        await conversation.submit(utterance, router: router, context: context)
        // 掌柜引擎那条路摆的卡不等：回来之后按。
        for id in services.previews.pendingIDs { press(id) }
        await conversation.waitUntilIdle()
        let turn = chat.turns.last ?? chat.begin(said: utterance, at: now, scrollsIntoView: false)
        var statuses: [String: AssistantPreviewStatus] = [:]
        for entry in services.eval.previews {
            if let id = entry["preview_id"]?.stringValue, let raw = entry["status"]?.stringValue,
               let status = AssistantPreviewStatus(rawValue: raw) { statuses[id] = status }
        }
        return Result(say: turn.say?.text, blocks: turn.blocks.map(blockName), previews: statuses,
                      snapshot: services.eval.snapshot(), turn: turn)
    }

    /// 按过哪几张（一张只按一次）。
    private final class Tapped {
        var ids: Set<String> = []
    }

    /// 按一张卡。
    private static func tapCard(_ id: String, _ tap: Tap, conversation: KeeperConversation, services: AssistantServices,
                              context: ModelContext, now: Date) {
        switch tap {
        case .approve:
            conversation.approve(id)
        case .decline:
            services.previews.decline(id)
        case .editAmountThenPay(let amount):
            // 与真用户同一条路：「改一下」→ 进店页（`editRoute`）→ 在页上改了金额付款 → 进店页把写好的那一张报回来（`pagePaid`）。
            guard let route = services.previews.editRoute(id), case .shopPay(_, let opened?) = route else {
                services.previews.yieldWaiting()
                return
            }
            var edited = opened
            edited.amount = amount
            let shop = KeeperChatDraftPay.shop(for: edited, context: context)
            if let payment = try? ReceiptWriter.pay(edited, shop: shop, learn: false, context: context, now: now) {
                services.previews.pagePaid(openedWith: opened, payment: payment, now: now)
            } else {
                services.previews.yieldWaiting()
            }
        case .none:
            services.previews.yieldWaiting()
        }
    }

    /// 块的档名（同 `KeeperChatBlock` 的 case 名）。
    static func blockName(_ block: KeeperChatBlock) -> String {
        switch block {
        case .draft: return "draft"
        case .confirm: return "confirm"
        case .stub: return "stub"
        case .answer: return "answer"
        case .receiptRow: return "receiptRow"
        case .statement: return "statement"
        case .trend: return "trend"
        case .day: return "day"
        case .power: return "power"
        case .picks: return "picks"
        case .gostrip: return "gostrip"
        case .consent: return "consent"
        case .needsCloud: return "needsCloud"
        case .line: return "line"
        }
    }
}

#endif
