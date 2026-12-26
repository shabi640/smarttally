//
//  ScriptedSubscriptionService.swift
//  finance · v7 第三轮 · 订阅的契约（单元 S0）· 假实现
//
//  状态可设、动作的结果可排演、时间走 `StreetClock`。⛔ 不调 StoreKit、不连网、不碰任何账号。
//  谁用：夹具 / 稿图屏 / 单测 / 界面测试（`SubscriptionLaunch` 在 DEBUG 构建里按启动参数装上它），以及各单元自己的单测。
//
//  怎么用：
//    let fake = ScriptedSubscriptionService(.never)            // 开在哪一档（`SubscriptionFixture`，日子照稿图）
//    fake.purchaseResults = [.failed(.init(.unknown)), .subscribed]   // 排演：第一次没过、第二次订上；排完了用 `purchaseFallback`
//    let center = SubscriptionCenter(service: fake)
//    …
//    fake.show(.expired)                                       // 中途换一档（等于苹果那边状态变了）
//    #expect(fake.calls == [.purchase, .purchase])             // 动作被调了几次、什么顺序
//
//  动作「成了」的时候快照怎么变（都用 `clock()` 当今天）：
//  · 购买回 `.subscribed`：还能用首月免费 ⇒ 首月免费中；用不上 ⇒ 订阅中、今天扣第一笔（`SubscriptionFixtures.subscribed`）；
//  · 恢复回 `.restored`：换成 `restoreSnapshot`（默认 = 稿图 104 订阅中）；
//  · 兑码回 `.redeemed`：稿图的 STREET50（`SubscriptionFixtures.redeemed`）；
//  · 管理弹层：照 `manageAction`（用户在苹果那一层里取消了 / 继续订了 / 什么都没做）。
//  别的结果快照不动。
//

import Foundation

@MainActor
final class ScriptedSubscriptionService: SubscriptionService {

    /// 被调过的动作。
    enum Call: String, Equatable, Sendable { case refresh, purchase, restore, manage, redeem, credentials }

    /// 用户在苹果的管理订阅弹层里做了什么。
    enum ManageAction: String, Equatable, Sendable {
        /// 看了看就关了。
        case none
        /// 取消了订阅。
        case cancel
        /// 已取消的又「继续订」了。
        case resubscribe
        /// 弹层没开成（`showManageSubscriptions` 回 false）。
        case fail
    }

    let store: SubscriptionSnapshotStore

    /// 假实现的「今天」。
    var clock: () -> Date = { StreetClock.now() }

    /// 排演：每调一次从头取走一个；取完了用后面那个 `…Fallback`。
    var purchaseResults: [SubscriptionPurchaseResult] = []
    var purchaseFallback: SubscriptionPurchaseResult = .subscribed
    var restoreResults: [SubscriptionRestoreResult] = []
    var restoreFallback: SubscriptionRestoreResult = .notFound
    var redeemResults: [SubscriptionRedeemResult] = []
    var redeemFallback: SubscriptionRedeemResult = .dismissed
    var manageAction: ManageAction = .none

    /// 恢复购买找到时换成哪张快照；nil = 稿图 104 订阅中。
    var restoreSnapshot: SubscriptionSnapshot?
    /// 下一次 `refresh()` 把快照换成它（用一次）；nil = `refresh()` 不动快照。
    var refreshSnapshot: SubscriptionSnapshot?
    /// 订着的时候 `credentials()` 给什么；nil = 给一份假的（见 `ScriptedSubscriptionService.fakeCredentials`）。
    var credentialsWhenEntitled: SubscriptionCredentials?

    private(set) var calls: [Call] = []

    init(_ fixture: SubscriptionFixture = .active) {
        store = SubscriptionSnapshotStore(fixture.snapshot)
    }

    init(snapshot: SubscriptionSnapshot) {
        store = SubscriptionSnapshotStore(snapshot)
    }

    // MARK: 设状态

    /// 换到稿图的某一档。
    func show(_ fixture: SubscriptionFixture) { store.publish(fixture.snapshot) }

    /// 换成任意一张快照。
    func set(_ snapshot: SubscriptionSnapshot) { store.publish(snapshot) }

    /// 把调用记录清掉。
    func forgetCalls() { calls = [] }

    /// 启动参数 `-v7SubScript` 给的结果（没写的那几项不动）。
    func apply(_ script: SubscriptionLaunchScript) {
        if let purchase = script.purchase { purchaseFallback = purchase }
        if let restore = script.restore { restoreFallback = restore }
        if let redeem = script.redeem { redeemFallback = redeem }
        if let manage = script.manage { manageAction = manage }
    }

    // MARK: SubscriptionService

    func refresh() async {
        calls.append(.refresh)
        if let next = refreshSnapshot {
            refreshSnapshot = nil
            store.publish(next)
        }
    }

    func purchase() async -> SubscriptionPurchaseResult {
        calls.append(.purchase)
        let result = purchaseResults.isEmpty ? purchaseFallback : purchaseResults.removeFirst()
        if result == .subscribed {
            store.publish(SubscriptionFixtures.subscribed(from: store.snapshot, now: clock()))
        }
        return result
    }

    func restore() async -> SubscriptionRestoreResult {
        calls.append(.restore)
        let result = restoreResults.isEmpty ? restoreFallback : restoreResults.removeFirst()
        if result == .restored, !store.snapshot.cloudEntitled {
            store.publish(restoreSnapshot ?? SubscriptionFixture.active.snapshot)
        }
        return result
    }

    @discardableResult
    func showManageSubscriptions() async -> Bool {
        calls.append(.manage)
        switch manageAction {
        case .none: return true
        case .cancel: store.publish(SubscriptionFixtures.cancelled(from: store.snapshot)); return true
        case .resubscribe: store.publish(SubscriptionFixtures.resumed(from: store.snapshot)); return true
        case .fail: return false
        }
    }

    func redeemOfferCode() async -> SubscriptionRedeemResult {
        calls.append(.redeem)
        let result = redeemResults.isEmpty ? redeemFallback : redeemResults.removeFirst()
        if result == .redeemed {
            store.publish(SubscriptionFixtures.redeemed(from: store.snapshot, now: clock()))
        }
        return result
    }

    func credentials() async -> SubscriptionCredentials? {
        calls.append(.credentials)
        guard store.snapshot.cloudEntitled else { return nil }
        return credentialsWhenEntitled ?? Self.fakeCredentials
    }

    /// 假凭据：不是 JWS，任何服务器都验不过（环境标成 `xcode`）。只用来让「订着 ⇒ 拿得到凭据」这条路在单测里走得通。
    static let fakeCredentials = SubscriptionCredentials(transactionJWS: "scripted.transaction.jws",
                                                         renewalInfoJWS: "scripted.renewal.jws",
                                                         originalTransactionID: "2000000000000001",
                                                         environment: .xcode)
}

// MARK: - 启动参数里的排演

/// `-v7SubScript purchase=failed,restore=found,redeem=redeemed,manage=cancel`（逗号隔开，哪几项都行；没写的用假实现的默认）。
/// 只在假实现装上时有用（DEBUG 构建，见 `SubscriptionLaunch`）。
///   purchase：subscribed（默认）· cancelled · pending · failed · offline
///   restore ：found · notfound（默认）· cancelled · offline
///   redeem  ：redeemed · dismissed（默认）· offline
///   manage  ：none（默认）· cancel · resubscribe · fail
struct SubscriptionLaunchScript: Equatable {
    var purchase: SubscriptionPurchaseResult?
    var restore: SubscriptionRestoreResult?
    var redeem: SubscriptionRedeemResult?
    var manage: ScriptedSubscriptionService.ManageAction?

    /// 纯函数。不认识的项、不认识的值都跳过（打一行警告）。
    static func parse(_ text: String?) -> SubscriptionLaunchScript {
        var script = SubscriptionLaunchScript()
        guard let text else { return script }
        for item in text.split(separator: ",") {
            let pair = item.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            guard pair.count == 2 else { continue }
            var known = true
            switch (pair[0], pair[1]) {
            case ("purchase", "subscribed"): script.purchase = .subscribed
            case ("purchase", "cancelled"): script.purchase = .userCancelled
            case ("purchase", "pending"): script.purchase = .pending
            case ("purchase", "failed"): script.purchase = .failed(SubscriptionPurchaseFailure(.unknown))
            case ("purchase", "offline"): script.purchase = .storeUnavailable
            case ("restore", "found"): script.restore = .restored
            case ("restore", "notfound"): script.restore = .notFound
            case ("restore", "cancelled"): script.restore = .userCancelled
            case ("restore", "offline"): script.restore = .storeUnavailable
            case ("redeem", "redeemed"): script.redeem = .redeemed
            case ("redeem", "dismissed"): script.redeem = .dismissed
            case ("redeem", "offline"): script.redeem = .unavailable
            case ("manage", let value):
                if let action = ScriptedSubscriptionService.ManageAction(rawValue: value) { script.manage = action } else { known = false }
            default: known = false
            }
            if !known { print("⚠️ -v7SubScript 不认识「\(item)」，跳过") }
        }
        return script
    }
}
