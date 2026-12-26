//
//  SubscriptionSettingsViews.swift
//  finance · v7 第三轮 · 单元 S2b —— 设置页（16 / 16b，`SettingsPage`）里订阅的两处
//
//  · `SettingsSubscriptionSection`：最上面一节「订阅 SUBSCRIPTION」+ 一行（稿图 16 `settingsPage` 的头两行）。九种状态各一句
//    （字在 `SubscriptionSettingsRow.make`，并排画在 144）；点了一律去 设置 › 订阅 的那一档；没扣成的两档右边是橙字。
//  · `SettingsConsentRow`：「掌柜联网」那个开关（新稿 145 五种状态；RULINGS F9-61）：只在真的联网时显示成开（订着、点过同意、自己没关）。
//    小字照状态（`SubscriptionConsentCopy`）；拨了之后做什么由设置页交给 `SettingsConsentToggle.handleFlip`（画法就是设置页现有的开关行）。
//  做成两个 struct、读环境里的 `SubscriptionCenter`：`SettingsPage` 的 body 里各只多一行（类型深度纪律）。
//

import SwiftUI

/// 设置最上面一节。body 是两块（节头 + 列表），摊进设置页的 `STFlow`。
struct SettingsSubscriptionSection: View {
    let lang: String

    @Environment(AppRouter.self) private var router
    @Environment(SubscriptionCenter.self) private var subscription

    var body: some View {
        let row = SubscriptionSettingsRow.make(snapshot: subscription.snapshot, lang: lang)
        STSectionHeader(L("订阅", "Subscription", lang), right: "SUBSCRIPTION")
            .stMargin(top: 0, bottom: 8)
        STList {
            STListRow(label: row.label, small: row.small, value: row.value, warn: row.warn,
                      onTap: { router.push(.subscription(.manage)) })
        }
    }
}

/// 「掌柜联网」那一行（稿图 16b；样子照「小票带位置」的开关行）。
/// 开关的样子只看三样：联网同意（设置页的镜像）、是不是自己关掉的（`SettingsConsentToggle.switchedOff`）、订阅快照（环境里那一份，
/// 订上了当场跟着变 —— 「订上了回来开关是开」）。
struct SettingsConsentRow: View {
    let lang: String
    /// 联网同意（设置页的 @State 镜像，回到这一页、拨过开关之后按存储重读）。
    let consent: AssistantConsent
    /// 往开 / 往关拨了（点没订阅那一行 = 往开拨）。
    var onFlip: (Bool) -> Void

    @Environment(SubscriptionCenter.self) private var subscription

    var body: some View {
        let snapshot = subscription.snapshot
        let state = SubscriptionConsentCopy.state(consent: consent, switchedOff: SettingsConsentToggle.switchedOff,
                                                  entitled: snapshot.cloudEntitled)
        STListRow(label: SettingsCopy.consentLabel(lang: lang),
                  small: SubscriptionConsentCopy.small(state, snapshot: snapshot, lang: lang),
                  toggle: Binding(get: { state == .online }, set: { onFlip($0) }),
                  onTap: state == .needsSubscription ? { onFlip(true) } : nil)
    }
}
