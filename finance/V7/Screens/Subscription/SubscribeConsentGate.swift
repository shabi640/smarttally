//
//  SubscribeConsentGate.swift
//  finance · 下一版 · 订阅前先出同意卡 —— 没点过联网同意的人点「开始订阅」「有优惠码？」「兑换」，先摆同意卡、点了「好，可以」再开苹果的弹层
//
//  依据：docs/v7/POST-1.0.md 第 1.8 条（设计在 RULINGS H5-130 第 36 小点写「上架之后可以做」）；RULINGS H5-150（所有者 2026-11-24：下一版做五件小事，
//  第二件就是这个）；待定单 102 / 103（所有者还没答，领班按建议先做：先出同意卡，点了「好，可以」再开付款）。所有者答了不一样的就改这一处。
//
//  现状（改之前）：没点过联网同意的人，在订阅页（稿图 99 / 102 / 111 / 146）或 设置 › 订阅 没订过那一页（134）点「开始订阅」、兑码，直接开苹果的付款 / 兑换弹层，
//  付了钱之后才第一次看到同意卡。改成：先出同意卡 →「好，可以」→ 订阅页出来、替他按刚才那颗钮 → 苹果的弹层。
//
//  管四颗钮（`StoreAction` 两种 × 两处）：订阅页的「开始订阅」「有优惠码？」（`PaywallController.purchase / redeem`）、134 的「开始订阅」与「兑换」
//  （`SubscriptionManagePage.purchase / redeem`；「优惠码 · 恢复购买」那一行在没订过那一档上有「兑换」，见 `SubscriptionManageModel` 的 `.never` 档 `tail()`）。
//  「恢复购买」不收钱、不在内。
//
//  判据不另写一份：就是设置里那颗开关的 `SettingsConsentToggle.flip(to: true, consent:, entitled: false, switchedOff:)`：
//    `.paywall`（已同意）→ 照旧直接办；
//    `.grantAndPaywall`（点过同意、自己在设置里关掉的）→ 先照设置开关那样把同意记回去，再直接办，不出卡；
//    `.consentCard`（没答过 / 答过「先不用」）→ 不办，改走出卡；
//    其余档（`.grant` / `.revoke` / `.none`，订着的）→ 照旧。订着的人调用这里时直接当「照旧」，不去读同意（`entitled` 为真就不进 `flip`）。
//
//  出卡：回到掌柜频道根页，在会话流里单开一轮摆现成的那张同意卡（`SettingsConsentToggle.showCard`，样子一个像素不变、不加字）；订阅页上点的先把订阅页收起
//  （`PaywallExit.askedConsent`，处理同 `.declined`）。卡上记一笔「答应了之后要做哪件事」（`KeeperConsentCardModel.then`）；点「好，可以」之后
//  `KeeperConversation.answerConsent` 在出订阅页之前设一个一次性的 `PaywallAutoStart.pending`，订阅页（来路 = 同意卡）一出来就取走、替他按那颗钮。
//  点「先不用」什么都不设、不付款。
//

import Foundation

/// 订阅这一头收钱的两件事：开始订阅（苹果的确认订阅弹层）、兑优惠码（苹果的兑换弹层）。
enum StoreAction: Equatable, Sendable {
    case purchase
    case redeem
}

enum SubscribeConsentGate {

    /// 点钮之后先做什么。
    enum Decision: Equatable, Sendable {
        /// 照旧往下办。
        case proceed
        /// 同意先记回去（点过同意、自己在设置里关掉的），再往下办。
        case recordConsentThenProceed
        /// 不办；先出同意卡。
        case askConsent
    }

    /// 纯函数：这颗钮现在该怎么办。`entitled` 为真（订着的）一律照旧；否则就是设置里那颗开关往开拨时的判据（`entitled: false` 那三档）。
    static func decide(consent: AssistantConsent, entitled: Bool, switchedOff: Bool) -> Decision {
        guard !entitled else { return .proceed }
        switch SettingsConsentToggle.flip(to: true, consent: consent, entitled: false, switchedOff: switchedOff) {
        case .consentCard: return .askConsent
        case .grantAndPaywall: return .recordConsentThenProceed
        case .paywall, .grant, .revoke, .none: return .proceed
        }
    }

    /// 读 / 写同意的几个口子。默认是 App 里真的那一份；订阅页在出现时把 `recordConsent` 换成带库的那一支（要 `ModelContext` 才发得出 `settingsChanged`），
    /// 单测整个换成自己的（⛔ 不碰用户的存储）。
    struct Hooks {
        var consent: @MainActor () -> AssistantConsent = { AssistantConsentStore.current }
        var switchedOff: @MainActor () -> Bool = { SettingsConsentToggle.switchedOff }
        /// 把「同意」记回去。默认只写存储（没有库发不了事件）；订阅页换成 `SettingsConsentToggle.set(true, context:)`，同设置里那颗开关的 `.grantAndPaywall`。
        var recordConsent: @MainActor () -> Void = { AssistantConsentStore.set(.granted, now: StreetClock.now()) }
    }

    /// 点钮之后先过这一道：true = 往下办（需要的话同意已经记回去了）；false = 不办，调用方接着去出卡（`offerCard`）。
    @MainActor
    static func clearToProceed(entitled: Bool, hooks: Hooks = Hooks()) -> Bool {
        switch decide(consent: hooks.consent(), entitled: entitled, switchedOff: hooks.switchedOff()) {
        case .proceed:
            return true
        case .recordConsentThenProceed:
            hooks.recordConsent()
            return true
        case .askConsent:
            return false
        }
    }

    /// 摆同意卡（单测换成自己的）。默认：回掌柜频道根页、单开一轮摆现成的那张卡（`SettingsConsentToggle.showCard`），卡上记着答应之后要做的那件事。
    /// 最后一轮已经摆着一张还没答的卡时不再摆第二张（`showCard` 的老规矩），而是把这次要做的事记到那张旧卡上（用户刚点了「开始订阅」/ 兑码，意图明确）：
    /// 旧卡点「好，可以」之后照样替他按那颗钮；旧卡要是押着一句话，顺序照旧 —— 先出订阅页替他按、订上了再接着办那一句（`KeeperConversation.answerConsent` 现有顺序）。
    @MainActor
    static var offerCard: (StoreAction, AppRouter) -> Void = { action, router in
        SettingsConsentToggle.showCard(router: router, chat: .shared, then: action)
    }
}

/// 一次性的「下一张订阅页一出来就替他按那颗钮」：同意卡上点「好，可以」之后、出订阅页之前设（`KeeperConversation.answerConsent`，只在卡上记着 `then` 时），
/// 订阅页回来之后（不管订没订上）清掉。订阅页（来路 = 同意卡）出现时取走；视图可能被建不止一次，所以取了就清，只取得到一次
/// （同 `PaywallMockup.presetNotice`：出现时取、取了就清）。
@MainActor
enum PaywallAutoStart {

    static var pending: StoreAction?

    /// 订阅页出现时取。只有来路是同意卡的那一张取得到；取了就清。
    static func take(for source: PaywallSource) -> StoreAction? {
        guard source == .consentCard, let action = pending else { return nil }
        pending = nil
        return action
    }
}
