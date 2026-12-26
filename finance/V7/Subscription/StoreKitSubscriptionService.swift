//
//  StoreKitSubscriptionService.swift
//  finance · v7 第三轮 · 订阅（单元 S1）· 契约 `SubscriptionService` 的真实现
//
//  **全 App 唯一许调 StoreKit 去碰订阅的地方**（COMMON-R3 第 6 条）。类型与方法名都对着本机 Xcode 27.2（27B52）
//  `iPhoneSimulator27.2.sdk` 的 `StoreKit.swiftinterface` 写；哪些行为是在本机 `SKTestSession` 上量过的、哪些没在真的
//  App Store 上验过，见 docs/v7/ai/S1-NOTES.md。
//
//  做的事：
//  · 取商品（`SubscriptionProduct.monthlyID`）、算快照：把 StoreKit 的值抄成 `SubscriptionStoreFacts`，交给
//    `SubscriptionSnapshotBuilder` 算（怎么算在那份文件里，这里不做判断）；
//  · 听 `Transaction.updates` 与 `SubscriptionInfo.Status.updates`：有动静就重取一遍；
//  · 购买（五种结果）、恢复购买、苹果的管理订阅弹层、苹果的兑换优惠码弹层（iOS 27.0 的新接口）；
//  · 给转发服务的凭据（当前订阅那笔交易与续订信息的 JWS）。
//
//  ⚠️ 这个工程里 `Transaction` 是账本的 SwiftData 模型，StoreKit 的那个一律写全名 `StoreKit.Transaction`。
//  ⚠️ 没有任何「当成订着」的口子：快照只来自 StoreKit 回的、本机验签通过的东西。
//

import Foundation
import StoreKit
import UIKit

@MainActor
final class StoreKitSubscriptionService: SubscriptionService {

    let store = SubscriptionSnapshotStore(.notLoaded)

    /// 取到的商品（取不到 = nil；每次 `refresh` 都重取，价钱和推介优惠跟着商店走）。
    private var product: Product?
    /// 订阅群组号：取到商品就有；商品没取到时从最新那笔交易上读（连不上商店也认得出「订着」）。
    private var groupID: String?
    private var listeners: [Task<Void, Never>] = []
    /// 正在取一遍 / 取的途中又来要的人（他们要的是「在我来之后才开始」的那一遍：这一遍取完再取一遍，取完一起叫醒）。
    private var refreshing = false
    private var refreshWaiters: [CheckedContinuation<Void, Never>] = []
    /// 取过至少一遍没有。
    private var loadedOnce = false
    /// 跟着快照一起存的凭据（`credentials()` 只读它，不碰 StoreKit）：每取一遍换一次，和快照说的是同一笔交易。
    private var cachedCredentials: SubscriptionCredentials?
    /// 同一种动作在办的那一次（又来一次 = 等它、用它的结果，不另开一张苹果的弹层）。
    private var purchasing: Task<SubscriptionPurchaseResult, Never>?
    private var restoring: Task<SubscriptionRestoreResult, Never>?
    private var redeeming: Task<SubscriptionRedeemResult, Never>?

    private let listens: Bool
    private var listening = false

    /// 建出来不碰 StoreKit；第一次 `refresh()` 才挂上那两条长听的流。
    /// `listens == false`：永远不挂（单测里一个进程会建好几个，各自 `refresh` 就够）。
    init(listens: Bool = true) {
        self.listens = listens
    }

    deinit {
        for task in listeners { task.cancel() }
    }

    // MARK: - 听变化

    private func startListening() {
        guard listens, !listening else { return }
        listening = true
        // 续订、等批准的买卖批下来、退款、别的设备上买的：都从这里来。验签通过的先 `finish()` 再重取。
        listeners.append(Task { [weak self] in
            for await update in StoreKit.Transaction.updates {
                if case .verified(let transaction) = update { await transaction.finish() }
                guard let self else { return }
                await self.refresh()
            }
        })
        // 自动续的开关、宽限期、到期这些只动状态、不一定带新交易的变化。
        listeners.append(Task { [weak self] in
            for await _ in Product.SubscriptionInfo.Status.updates {
                guard let self else { return }
                await self.refresh()
            }
        })
    }

    // MARK: - 取一遍

    /// 重新取一遍。**可重入、不抛错；回来时快照（和跟着它走的 `SubscriptionGate`、凭据）已经是新的**：
    /// 同一时刻只取一遍；取的途中又来要的人排着，这一遍取完再取一遍（那一遍是在他们来之后才开始的），取完才叫醒 ——
    /// 所以谁的 `refresh()` 回来，读到的都不会是他来之前的旧值（转发层在服务器回「订阅不对」之后就是这么用的）。
    func refresh() async {
        startListening()
        if refreshing {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in refreshWaiters.append(continuation) }
            return
        }
        refreshing = true
        await refreshOnce()
        while !refreshWaiters.isEmpty {
            let batch = refreshWaiters
            refreshWaiters = []
            await refreshOnce()
            for waiter in batch { waiter.resume() }
        }
        refreshing = false
    }

    private func refreshOnce() async {
        let loaded = await loadFacts()
        let facts = loaded.facts
        var next = SubscriptionSnapshotBuilder.snapshot(from: facts, money: { [product] amount, code in
            Self.money(amount, code, product: product)
        })
        var credentials = loaded.credentials
        if loaded.statusFailed, facts.status == nil {
            // 状态这一趟没问到（本机量过：这时 `currentEntitlements` 也是空的）：订阅那一半照上一次问到的留着，只换商品与价钱；
            // 凭据也留着上一次的（和快照说的还是同一笔）。上一次是「订着」就还是订着 —— 不因为一次没问到就把付了钱的人关在外面；
            // 从来没问到过（冷启动）就还是没订、没有凭据。
            var kept = store.snapshot
            kept.catalog = next.catalog
            kept.price = next.price
            kept.intro = next.intro
            if kept.state == .never { kept.introEligible = next.introEligible }
            next = kept
            credentials = cachedCredentials
        }
        // 先换凭据再换快照：`publish` 当场通知出去（闸、观察的人），那一刻两样必须已经对上。
        cachedCredentials = next.cloudEntitled ? credentials : nil
        loadedOnce = true
        store.publish(next)
    }

    /// 动作成了之后：重取到快照跟上为止（本机量过：交易回来之后 `status` 要过一小会儿才跟上，尤其是到期之后重新订）。
    /// 契约要「动作回来之前快照已经是新的」；等够 `seconds` 还没跟上就照现在的回（之后 `Transaction.updates` / 回前台还会再取）。
    private func refresh(until done: (SubscriptionSnapshot) -> Bool, seconds: Double = 3) async {
        let deadline = Date().addingTimeInterval(seconds)
        while true {
            await refresh()
            if done(store.snapshot) || Date() >= deadline { return }
            try? await Task.sleep(nanoseconds: 150_000_000)
        }
    }

    /// 屏上的钱：币种和商品一样就用商品的 `priceFormatStyle`（和 `displayPrice` 同一个写法），否则按币种码排。
    static func money(_ amount: Decimal, _ code: String, product: Product?) -> String {
        if let product, product.priceFormatStyle.currencyCode == code { return amount.formatted(product.priceFormatStyle) }
        return amount.formatted(.currency(code: code))
    }

    /// `statusFailed`：状态这一趟没问到（`status(for:)` 抛了错）。`credentials`：这一趟问到的那份状态对着的凭据（没在订 = nil）。
    private func loadFacts() async -> (facts: SubscriptionStoreFacts, statusFailed: Bool, credentials: SubscriptionCredentials?) {
        var facts = SubscriptionStoreFacts()
        var credentials: SubscriptionCredentials?

        // ① 商品与价钱。抛错 / 回空 = 没取到（连不上、这个地区不卖）。
        do {
            if let found = try await Product.products(for: [SubscriptionProduct.monthlyID]).first {
                product = found
                facts.catalog = .ready
            } else {
                product = nil
                facts.catalog = .unreachable
            }
        } catch {
            product = nil
            facts.catalog = .unreachable
        }
        if let product, let info = product.subscription {
            groupID = info.subscriptionGroupID
            facts.product = Self.catalog(product, info)
        }

        // ② 交易记录（iOS 18.4 起；本机量过：每一次续订各一笔）。
        for await result in StoreKit.Transaction.all(for: SubscriptionProduct.monthlyID) {
            guard case .verified(let transaction) = result else { continue }
            facts.history.append(Self.purchase(transaction))
            if groupID == nil { groupID = transaction.subscriptionGroupID }
        }

        // ③ 还能不能用首月免费。
        if let groupID { facts.introEligible = await Product.SubscriptionInfo.isEligibleForIntroOffer(for: groupID) }

        // ④ 状态。
        guard let groupID else { return (facts, false, nil) }      // 没商品、也没交易：没订过
        var statusFailed = false
        do {
            let statuses = try await Product.SubscriptionInfo.status(for: groupID)
            let picked = Self.pick(statuses)
            facts.status = picked.flatMap(Self.status)
            credentials = picked.flatMap(Self.credentials)
        } catch {
            statusFailed = true
        }
        if statusFailed {
            // 状态取不到：苹果说现在有权用的那一笔还在（`currentEntitlements`）就照它当作订着，别把付了钱的人关在外面；
            // 续订信息这一趟没有（会不会续、下次扣多少都不知道）。两样都问不到 ⇒ 不拿交易记录自己猜「到没到期」，
            // 留给 `refresh` 照上一次问到的办（本机量过：模拟状态问不到时 `currentEntitlements` 也是空的）。
            for await result in StoreKit.Transaction.currentEntitlements(for: SubscriptionProduct.monthlyID) {
                guard case .verified(let transaction) = result, transaction.revocationDate == nil else { continue }
                facts.status = SubscriptionStoreFacts.Status(state: .subscribed, latest: Self.purchase(transaction), renewal: nil)
                credentials = Self.credentials(transaction: result, renewalInfoJWS: nil)
            }
        }
        return (facts, statusFailed, credentials)
    }

    // MARK: - StoreKit → 事实

    /// 群组里可能不止一份状态（自己买的 + 家人共享来的）：只看这件商品、交易验签通过的；挑最「在订」的那一份。
    private static func pick(_ statuses: [Product.SubscriptionInfo.Status]) -> Product.SubscriptionInfo.Status? {
        func rank(_ state: Product.SubscriptionInfo.RenewalState) -> Int {
            switch state {
            case .subscribed: return 0
            case .inGracePeriod: return 1
            case .inBillingRetryPeriod: return 2
            case .expired: return 3
            case .revoked: return 4
            default: return 5
            }
        }
        return statuses
            .filter { status in
                guard case .verified(let transaction) = status.transaction else { return false }
                return transaction.productID == SubscriptionProduct.monthlyID
            }
            .min { rank($0.state) < rank($1.state) }
    }

    private static func status(_ status: Product.SubscriptionInfo.Status) -> SubscriptionStoreFacts.Status? {
        guard case .verified(let transaction) = status.transaction else { return nil }
        let state: SubscriptionStoreFacts.RenewalState
        switch status.state {
        case .subscribed: state = .subscribed
        case .expired: state = .expired
        case .inBillingRetryPeriod: state = .inBillingRetryPeriod
        case .inGracePeriod: state = .inGracePeriod
        case .revoked: state = .revoked
        default: state = .unknown
        }
        var renewal: SubscriptionStoreFacts.Renewal?
        if case .verified(let info) = status.renewalInfo {
            let reason: SubscriptionStoreFacts.ExpirationReason?
            switch info.expirationReason {
            case nil: reason = nil
            case .autoRenewDisabled?: reason = .autoRenewDisabled
            case .billingError?: reason = .billingError
            case .didNotConsentToPriceIncrease?: reason = .didNotConsentToPriceIncrease
            case .productUnavailable?: reason = .productUnavailable
            default: reason = .unknown
            }
            renewal = SubscriptionStoreFacts.Renewal(willAutoRenew: info.willAutoRenew, expirationReason: reason,
                                                     gracePeriodExpirationDate: info.gracePeriodExpirationDate,
                                                     offer: info.offer.map(offer), renewalDate: info.renewalDate,
                                                     renewalPrice: info.renewalPrice, currencyCode: info.currency?.identifier,
                                                     startDate: info.recentSubscriptionStartDate)
        }
        return SubscriptionStoreFacts.Status(state: state, latest: purchase(transaction), renewal: renewal)
    }

    private static func purchase(_ transaction: StoreKit.Transaction) -> SubscriptionStoreFacts.Purchase {
        SubscriptionStoreFacts.Purchase(id: transaction.id, originalID: transaction.originalID,
                                        purchaseDate: transaction.purchaseDate, expirationDate: transaction.expirationDate,
                                        price: transaction.price, currencyCode: transaction.currency?.identifier,
                                        offer: transaction.offer.map(offer), revocationDate: transaction.revocationDate,
                                        familyShared: transaction.ownershipType == .familyShared)
    }

    private static func offer(_ offer: StoreKit.Transaction.Offer) -> SubscriptionStoreFacts.Offer {
        let kind: SubscriptionStoreFacts.OfferKind
        switch offer.type {
        case .introductory: kind = .introductory
        case .promotional: kind = .promotional
        case .code: kind = .code
        case .winBack: kind = .winBack
        default: kind = .other
        }
        let mode: SubscriptionOffer.Mode?
        switch offer.paymentMode {
        case nil: mode = nil
        case .freeTrial?: mode = .freeTrial
        case .payAsYouGo?: mode = .payAsYouGo
        case .payUpFront?: mode = .payUpFront
        case .oneTime?: mode = .oneTime
        default: mode = nil
        }
        return SubscriptionStoreFacts.Offer(id: offer.id, kind: kind, mode: mode)
    }

    private static func unit(_ unit: Product.SubscriptionPeriod.Unit) -> SubscriptionIntro.Unit {
        switch unit {
        case .day: return .day
        case .week: return .week
        case .month: return .month
        case .year: return .year
        @unknown default: return .month
        }
    }

    private static func catalog(_ product: Product, _ info: Product.SubscriptionInfo) -> SubscriptionStoreFacts.Catalog {
        let code = product.priceFormatStyle.currencyCode
        var intro: SubscriptionIntro?
        if let offer = info.introductoryOffer {
            let mode: SubscriptionIntro.Mode?
            switch offer.paymentMode {
            case .freeTrial: mode = .freeTrial
            case .payAsYouGo: mode = .payAsYouGo
            case .payUpFront: mode = .payUpFront
            default: mode = nil
            }
            if let mode {
                intro = SubscriptionIntro(mode: mode,
                                          price: SubscriptionPrice(amount: offer.price, currencyCode: code, display: offer.displayPrice),
                                          unit: unit(offer.period.unit), value: offer.period.value, count: offer.periodCount)
            }
        }
        return SubscriptionStoreFacts.Catalog(price: product.price, displayPrice: product.displayPrice, currencyCode: code,
                                              intro: intro, periodUnit: unit(info.subscriptionPeriod.unit),
                                              periodValue: info.subscriptionPeriod.value)
    }

    // MARK: - 购买

    func purchase() async -> SubscriptionPurchaseResult {
        if let purchasing { return await purchasing.value }
        let task = Task { @MainActor in await self.runPurchase() }
        purchasing = task
        let result = await task.value
        purchasing = nil
        return result
    }

    private func runPurchase() async -> SubscriptionPurchaseResult {
        if product == nil { await refresh() }
        guard let product else { return .storeUnavailable }
        let result: SubscriptionPurchaseResult
        do {
            let outcome: Product.PurchaseResult
            if let scene = Self.activeScene() {
                outcome = try await product.purchase(confirmIn: scene, options: [])
            } else {
                outcome = try await product.purchase(options: [])
            }
            switch outcome {
            case .success(.verified(let transaction)):
                await transaction.finish()
                await refresh(until: { $0.cloudEntitled && $0.charges.contains { $0.id == String(transaction.id) } })
                // 回来的那一笔自己就已经到期 / 撤销了（本机量到：对「过去买的、已到期」的订阅再买，SKTestSession 把旧交易当成功回来）
                // ⇒ 这不是订上了；快照没跟着变成订着，就照实回「没订成」，不让界面摆「订上了」。
                let current = transaction.revocationDate == nil && (transaction.expirationDate ?? .distantFuture) > Date()
                if !current, !store.snapshot.cloudEntitled { return .failed(SubscriptionPurchaseFailure(.unknown)) }
                return .subscribed
            case .success(.unverified):
                result = .failed(SubscriptionPurchaseFailure(.unverified))
            case .userCancelled:
                result = .userCancelled
            case .pending:
                result = .pending
            @unknown default:
                result = .failed(SubscriptionPurchaseFailure(.unknown))
            }
        } catch {
            result = Self.purchaseResult(for: error)
        }
        await refresh()
        return result
    }

    /// StoreKit 抛的错 → 契约的结果（纸条表，契约 §4.3）。⚠️ 这里分不出「卡过期 / 余额不够」：那一级的原因苹果只在它自己的弹层里说。
    static func purchaseResult(for error: Error) -> SubscriptionPurchaseResult {
        let text = (error as? LocalizedError)?.errorDescription
        if let error = error as? StoreKitError {
            switch error {
            case .userCancelled: return .userCancelled
            case .networkError: return .storeUnavailable
            case .notAvailableInStorefront: return .failed(SubscriptionPurchaseFailure(.notAvailableInStorefront, appleText: text))
            default: return .failed(SubscriptionPurchaseFailure(.unknown, appleText: text))
            }
        }
        if let error = error as? Product.PurchaseError {
            switch error {
            case .purchaseNotAllowed: return .failed(SubscriptionPurchaseFailure(.notAllowed, appleText: text))
            case .productUnavailable: return .failed(SubscriptionPurchaseFailure(.productUnavailable, appleText: text))
            case .ineligibleForOffer: return .failed(SubscriptionPurchaseFailure(.ineligibleForOffer, appleText: text))
            default: return .failed(SubscriptionPurchaseFailure(.unknown, appleText: text))
            }
        }
        return .failed(SubscriptionPurchaseFailure(.unknown, appleText: text))
    }

    // MARK: - 恢复购买

    func restore() async -> SubscriptionRestoreResult {
        if let restoring { return await restoring.value }
        let task = Task { @MainActor in await self.runRestore() }
        restoring = task
        let result = await task.value
        restoring = nil
        return result
    }

    private func runRestore() async -> SubscriptionRestoreResult {
        do {
            try await AppStore.sync()
        } catch StoreKitError.userCancelled {
            await refresh()
            return .userCancelled
        } catch {
            await refresh()
            return .storeUnavailable
        }
        await refresh()
        return store.snapshot.cloudEntitled ? .restored : .notFound
    }

    // MARK: - 苹果的两张弹层

    @discardableResult
    func showManageSubscriptions() async -> Bool {
        guard let scene = Self.activeScene() else { return false }
        do {
            if let groupID {
                try await AppStore.showManageSubscriptions(in: scene, subscriptionGroupID: groupID)
            } else {
                try await AppStore.showManageSubscriptions(in: scene)
            }
        } catch {
            await refresh()
            return false
        }
        await refresh()
        return true
    }

    func redeemOfferCode() async -> SubscriptionRedeemResult {
        if let redeeming { return await redeeming.value }
        let task = Task { @MainActor in await self.runRedeem() }
        redeeming = task
        let result = await task.value
        redeeming = nil
        return result
    }

    private func runRedeem() async -> SubscriptionRedeemResult {
        guard let presenter = Self.topViewController() else { return .unavailable }
        let result: SubscriptionRedeemResult
        do {
            // iOS 27.0 的新接口：兑成了直接回那笔交易（老的 `presentOfferCodeRedeemSheet(in:)` 在 27.0 标了废弃，不回结果）。
            let outcome = try await AppStore.presentOfferCodeRedeemSheet(from: presenter, options: [])
            if case .verified(let transaction) = outcome {
                await transaction.finish()
                await refresh(until: { $0.cloudEntitled })
                return .redeemed
            } else {
                result = .dismissed
            }
        } catch StoreKitError.userCancelled {
            result = .dismissed
        } catch {
            result = .unavailable
        }
        await refresh()
        return result
    }

    // MARK: - 凭据

    /// **便宜**：只读跟着快照存的那一份，不碰 StoreKit、不走网络（转发层每一个掌柜请求之前都调一次）。
    /// 一遍都没取过时才先取一遍。给的永远是最近一遍取到的那份状态对着的交易 —— 续订之后重取过，就是新一期那一笔；
    /// `originalTransactionID` 取自同一笔交易（和 JWS 里的一致）。没在订（含过了宽限期）= nil。
    func credentials() async -> SubscriptionCredentials? {
        if !loadedOnce { await refresh() }
        guard store.snapshot.cloudEntitled else { return nil }
        return cachedCredentials
    }

    /// 一份状态对着的凭据：订着（`subscribed` / `inGracePeriod`）而且交易本机验签通过才有。
    private static func credentials(_ status: Product.SubscriptionInfo.Status) -> SubscriptionCredentials? {
        guard status.state == .subscribed || status.state == .inGracePeriod else { return nil }
        var renewalJWS: String?
        if case .verified = status.renewalInfo { renewalJWS = status.renewalInfo.jwsRepresentation }
        return credentials(transaction: status.transaction, renewalInfoJWS: renewalJWS)
    }

    private static func credentials(transaction result: VerificationResult<StoreKit.Transaction>,
                                    renewalInfoJWS: String?) -> SubscriptionCredentials? {
        guard case .verified(let transaction) = result else { return nil }
        let environment: SubscriptionCredentials.Environment
        switch transaction.environment {
        case .production: environment = .production
        case .sandbox: environment = .sandbox
        case .xcode: environment = .xcode
        default: environment = .other
        }
        return SubscriptionCredentials(transactionJWS: result.jwsRepresentation, renewalInfoJWS: renewalInfoJWS,
                                       originalTransactionID: String(transaction.originalID), environment: environment)
    }

    // MARK: - 从哪个窗口弹

    private static func activeScene() -> UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
    }

    private static func topViewController() -> UIViewController? {
        guard let scene = activeScene() else { return nil }
        let window = scene.keyWindow ?? scene.windows.first
        var top = window?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }
}
