//
//  SubscriptionStateBoards.swift
//  finance · v7 第三轮 S4 —— 稿图 144 / 145：设置里和订阅有关的两行在各种状态下的样子（对照板）
//
//  ⚠️ 这是对照，不是一屏真的页面（新稿 §3.19「设置里的两行」：真的设置页上一次只有其中一行）。只有稿图屏 `144-settings-sub-states` /
//  `145-settings-online-states` 推得到这两页（`STRoute.subscription(.boardSettings | .boardOnline)`），App 里没有入口。
//  每一行的字都是 App 里那一行真的字：144 用 `SubscriptionSettingsRow.make` 喂九档夹具快照，145 用 `SubscriptionConsentCopy` 的五种状态 ——
//  对照板和设置页不会各说各的。
//
//  screens.html（383eaeea）`stRows` / kit.css「144 / 145」那一节：
//    .page.full.states { hdrBack(掌柜, 账本设置) · sec(订阅 | 掌柜联网, 这一行的九 / 五种样子) · 每一行：.stcap「什么时候」→ .list（一行）→ .sttap「点了去哪」 }
//    .states .stcap { margin: 9px 0 0; font: 700 9px/1 mono; letter-spacing: .2em; color: --ink-2; flex; gap: 8px }
//    .states .stcap::before { 8×8; background: --lime; border: 2px solid --black }
//    .states .list { margin-top: 5px }   .states .compact .stcap { margin-top: 6px }   .states .compact .list { margin-top: 4px }
//    .states .sttap { margin: 5px 0 2px 18px; font: 400 10px/1.5 mono; letter-spacing: .04em; color: --ink-2 }
//    .states .li[data-warn] .val { color: --orange; font-weight: 700 }   .states .sk { margin-top: 14px }
//  144 的九行包在 `.compact` 里（列表行矮一档）；145 不是。
//  返回钮上的「掌柜」（iPhone Duo · D6）：原来写死，改读 `router.backLabelChannel` 的频道名。一格时这两页永远在掌柜栈（稿图屏 prepare 是 `go(.keeper)` 再设 `path`；
//  App 里没有入口）⇒ `backLabelChannel` = `channel` = 掌柜 ⇒ 手机上仍是「掌柜 / Keeper」，字一样；两格时写右格的频道名。
//

import SwiftUI

/// 稿图 144：设置第一行「Smart Tally 月付」的九种样子。
struct SubscriptionSettingsBoard: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.stEnglish) private var en

    /// 九档，次序照稿图。
    static let states: [(fixture: SubscriptionFixture, zh: String, en: String)] = [
        (.trial, "首月免费中", "In the free month"),
        (.active, "订阅中", "Active"),
        (.promo, "优惠码用着", "On an offer code"),
        (.cancelled, "取消了，还没到期", "Cancelled, not ended yet"),
        (.grace, "没扣成，宽限期里", "Payment failed, in the grace period"),
        (.retry, "没扣成，过了宽限期", "Payment failed, grace period over"),
        (.expired, "到期了", "Ended"),
        (.revoked, "退款了", "Refunded"),
        (.never, "没订过", "Never subscribed"),
    ]

    var body: some View {
        let lang = en ? "en" : "zh-Hans"
        STPage(full: true) {
            STBackHeader(back: router.backLabelChannel.title(english: en), title: L("账本设置", "Settings", lang), onBack: { router.pop() })
            STSectionHeader(L("订阅", "Subscription", lang), right: L("这一行的九种样子", "nine states of this row", lang))
            ForEach(Array(Self.states.enumerated()), id: \.offset) { _, state in
                let row = SubscriptionSettingsRow.make(snapshot: state.fixture.snapshot, lang: lang)
                SubscriptionBoardCaption(text: L(zh: state.zh, en: state.en, lang), compact: true)
                STList(compact: true) {
                    STListRow(label: row.label, small: row.small, value: row.value, warn: row.warn, onTap: {})
                }
                .stMargin(top: 4)
            }
        }
    }
}

/// 稿图 145：「掌柜联网」那个开关的五种样子 + 掌柜一句（只在真的联网时显示成开）。
struct SubscriptionOnlineBoard: View {
    @Environment(AppRouter.self) private var router
    @Environment(\.stEnglish) private var en

    /// 五种，次序照稿图：哪一种、开关开不开、点了怎么样。
    static let states: [(state: SubscriptionConsentCopy.State, zh: String, en: String, on: Bool, tapZh: String, tapEn: String)] = [
        (.online, "订着 · 点过同意 · 开着", "Subscribed · consented · on", true,
         "点了：关掉，不问为什么；掌柜改用手机自带的", "Tap: off, no questions; the Keeper goes on-device"),
        (.switchedOff, "订着 · 自己关掉的", "Subscribed · turned off by you", false,
         "点了：直接打开，不再问同意", "Tap: on at once; consent isn't asked again"),
        (.notAsked, "订着 · 还没点过同意", "Subscribed · no consent yet", false,
         "点了：出同意卡（88，不带价钱那一行），点「好，可以」才开", "Tap: consent card (88, no price line), then on"),
        (.needsSubscription, "没订 · 点过同意", "Not subscribed · consented", false,
         "点了：去订阅页（146），不再问同意；订上了才显示成开", "Tap: subscription page (146); on once subscribed"),
        (.needsSubscription, "没订 · 也没点过同意", "Not subscribed · no consent yet", false,
         "点了：先出同意卡（88，带价钱那一行），同意了再去订阅页", "Tap: consent card (88, with price), then subscribe"),
    ]

    var body: some View {
        let lang = en ? "en" : "zh-Hans"
        // 小字里的价钱取「没订过」那一档夹具的（£2.99，StoreKit 给的写法）；订着的三种小字不带价钱。
        let priced = SubscriptionFixture.never.snapshot
        let only = L("只在真的联网时", "only when the Keeper is really online", lang)
        STPage(full: true) {
            STBackHeader(back: router.backLabelChannel.title(english: en), title: L("账本设置", "Settings", lang), onBack: { router.pop() })
            STSectionHeader(L("掌柜联网", "Keeper online", lang), right: L("这一行的五种样子", "five states of this row", lang))
            ForEach(Array(Self.states.enumerated()), id: \.offset) { _, state in
                SubscriptionBoardCaption(text: L(zh: state.zh, en: state.en, lang), compact: false)
                STList {
                    STListRow(label: SettingsCopy.consentLabel(lang: lang),
                              small: SubscriptionConsentCopy.small(state.state, snapshot: priced, lang: lang),
                              toggle: .constant(state.on))
                }
                .stMargin(top: 5)
                SubscriptionBoardTap(text: L(zh: state.tapZh, en: state.tapEn, lang))
            }
            STKeeperBubble(L("这颗开关\(only)才显示成开：订着、点过同意、自己没关，三样都在。价钱取 Apple 给的那个数，取不到就不写数。",
                             "This switch shows on \(only): subscribed, consented, not turned off. The price is Apple's; with none, no number is shown.",
                             lang),
                           bold: [only], paper: true)
                .stMargin(top: 14)
        }
    }
}

/// `.states .stcap`：一颗荧光黄小方块 + 一行等宽粗体小字（「什么时候」）。
/// 小方块是 `::before { width: 8px; height: 8px; border: 2px }`，盒子按 content-box 算 ⇒ 连边一共 12×12（量的白天稿图 144 / 145：@2x 24px 宽）。
private struct SubscriptionBoardCaption: View {
    let text: String
    let compact: Bool

    var body: some View {
        HStack(spacing: 8) {
            Rectangle()
                .fill(ST.Color.lime)
                .frame(width: 12, height: 12)
                .stBorder(2, ST.Color.black)
            Text(verbatim: text)
                .stType(.mono(9, bold: true, lh: 1, em: 0.2))
                .foregroundStyle(ST.Color.ink2)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .stMargin(top: compact ? 6 : 9)
    }
}

/// `.states .sttap`：一行等宽小字（「点了去哪」），左边空出 18。
/// `margin: 5px 0 2px 18px` 的下边 2 是外边距，和下一行 `.stcap` 的上边 9（或掌柜那一句的 14）折叠掉 ⇒ 交给 STFlow 折叠，⛔ 别写成 padding
///（写成 padding 时每一块多 2pt：量的白天中文稿图 145，上一块下边框的下沿到下一块上边框的上沿，稿图 46pt、写成 padding 的 App 48pt）。
private struct SubscriptionBoardTap: View {
    let text: String

    var body: some View {
        Text(verbatim: text)
            .stType(.mono(10, lh: 1.5, em: 0.04))
            .foregroundStyle(ST.Color.ink2)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 18)
            .stMargin(top: 5, bottom: 2)
    }
}
