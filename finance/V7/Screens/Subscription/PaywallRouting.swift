//
//  PaywallRouting.swift
//  finance · v7 第三轮 · 单元 S2a —— 订阅页从哪来、怎么摆出来、收起之后落到哪
//
//  订阅页（99 / 102 / 111）是一条路由 `STRoute.paywall(来路)`：推到**当前频道**的栈上（整页，壳不摆竖栏和掌柜条），
//  所以「先不订」/ 左上的「‹」就是退回来的地方。页上点「使用条款 / 隐私政策」直接开网页（RULINGS F9-56，S4；原来是再推 72 关于）。
//  订上了（101 / 123）是一层覆盖 `STOverlay.subscribed`，盖在退回去的那一页上。
//
//  四种来路（`PaywallSource`）：
//  · `onboarding`      引导走完 / 被跳过（F8-34）。出口的字是「先不订，进街区」，退出 = 完成引导、进街区；
//  · `consentCard`     同意卡的「好，可以」之后发现没订阅（F8-35；S1 经 `SubscriptionCenter.requestPaywall(.consentCard)` 发）；
//  · `settingsToggle`  设置里的联网开关打开之后发现没订阅（同上，`.settingsToggle`）；
//  · `link`            页面上自己点进来的（设置第一行、到期纸条的「续上」—— S2b 的入口）。
//  后三种出口的字是「先不订」，退出 = 回到来的那一页。
//
//  「该出订阅页了」的信号（契约 SUB-CONTRACT.md §3.2）：`install(router:)` 把 `onPaywallRequested` 接到 `open`；
//  订阅页收起（订上了、「先不订」、恢复找到了、被深链顶掉）一律 `SubscriptionCenter.finishPaywall()` 了结那一次。
//

import Foundation
import SwiftData

/// 订阅页是从哪来的。rawValue 只进日志。
enum PaywallSource: String, Hashable, Sendable, CaseIterable {
    case onboarding
    case consentCard
    case settingsToggle
    case link

    init(_ origin: SubscriptionPaywallOrigin) {
        switch origin {
        case .consentCard: self = .consentCard
        case .settingsToggle: self = .settingsToggle
        }
    }
}

/// 订阅页是怎么收起的。
enum PaywallExit: Equatable, Sendable {
    /// 「先不订」/ 左上的「‹」。
    case declined
    /// 订上了（买的、兑码兑成的、等批准的那一笔批下来了）→ 101 / 123。
    case subscribed
    /// 恢复购买找到了 → 不出小票，回去并在掌柜条上说一句。
    case restored
}

extension STRoute {
    var isPaywall: Bool {
        if case .paywall = self { return true }
        return false
    }
}

@MainActor
enum PaywallRouting {

    /// 「看订阅」去哪（101 / 123 的左钮）：设置 › 订阅（S2b 的 `STRoute.subscription(.manage)`；S4 合线时接上）。
    /// 已经在设置里（从设置的开关 / 第一行订上的）就只推一页，别处来的栈 = 设置 → 订阅（`SubscriptionNav.openManage`）。
    static var showSubscription: @MainActor (AppRouter) -> Void = { router in
        SubscriptionNav.openManage(router)
    }

    /// 启动时接一次（`RootComposition.wire`）：有人要出订阅页 ⇒ 推到当前频道的栈上。
    static func install(router: AppRouter, center: SubscriptionCenter? = nil) {
        (center ?? .shared).onPaywallRequested = { [weak router] request in
            guard let router else { return }
            open(PaywallSource(request.origin), router: router)
        }
    }

    /// 把订阅页摆出来。已经在订阅页上（上一次还没收起）就不再推一张。
    static func open(_ source: PaywallSource, router: AppRouter) {
        router.dismissSheet()
        router.hideOverlay()
        if router.path.last?.isPaywall == true { return }
        router.push(.paywall(source))
    }

    /// 哪个频道的栈上还摆着订阅页（订阅页被 72 关于盖住时也算开着）。
    static func isOpen(_ router: AppRouter) -> Bool {
        STChannel.allCases.contains { router.path(for: $0).contains(where: \.isPaywall) }
    }

    /// 订阅页收起：把它从栈上拿掉 → 引导里就完成引导 → 了结「该出订阅页了」那一次 → 订上了摆小票 / 恢复了说一句。
    static func close(_ exit: PaywallExit, source: PaywallSource, router: AppRouter, context: ModelContext,
                      center: SubscriptionCenter? = nil, say: (String) -> Void = { _ in },
                      lang: String = AppLanguage.current) {
        let center = center ?? .shared
        let rest = router.path.filter { !$0.isPaywall }
        if rest.count != router.path.count { router.setPath(rest, for: router.channel) }
        if source == .onboarding, router.onboarding != nil {
            OnboardingProgress.finish(router: router, context: context)
        }
        center.finishPaywall()
        switch exit {
        case .declined:
            break
        case .subscribed:
            router.show(.subscribed)
        case .restored:
            say(PaywallCopy.restored(until: center.snapshot.period?.end, lang: lang))
        }
    }

    /// 订阅页不是自己收起的（深链把栈清了、频道被重置）：栈上已经没有它 ⇒ 照样了结那一次。订阅页的 `onDisappear` 调。
    static func pageDisappeared(router: AppRouter, center: SubscriptionCenter? = nil) {
        if !isOpen(router) { (center ?? .shared).finishPaywall() }
    }
}

// MARK: - 订上了之后落在哪（101 / 123 右钮的字）

/// 小票收起之后人在哪一页。
/// `subscription` = 设置 › 订阅那一页（134「开始订阅」直接订上的、132 / 133「续上」去 111 订上的）：右钮「回设置 › 订阅」（UI-SPEC 135「从设置来的回设置 › 订阅」，S4 收尾）。
enum SubscribedPlace: Equatable, Sendable {
    case street, keeper, settings, subscription, elsewhere

    @MainActor
    init(router: AppRouter) {
        if case .settings? = router.path.last { self = .settings; return }
        if case .subscription(.manage)? = router.path.last { self = .subscription; return }
        guard router.path.isEmpty else { self = .elsewhere; return }
        switch router.channel {
        case .street: self = .street
        case .keeper: self = .keeper
        default: self = .elsewhere
        }
    }
}
