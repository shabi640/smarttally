//
//  SubscriptionService.swift
//  finance · v7 第三轮 · 订阅的契约（单元 S0；全文说明见 docs/v7/ai/SUB-CONTRACT.md）
//
//  动作只走这个协议（COMMON-R3 第 6 条）。三个实现：
//  · `StoreKitSubscriptionService`（S1 写）—— 唯一许调 StoreKit 的地方；
//  · `ScriptedSubscriptionService`（本目录）—— 假的：状态可设、动作的结果可排演，夹具 / 单测 / 界面测试用；
//  · `PlaceholderSubscriptionService`（本文件底下）—— S1 合流之前生产里的占位：永远没订过、价钱没取到。
//
//  这份文件⛔ 不 import StoreKit。协议里没有任何 StoreKit / UIKit 类型：弹层从哪个窗口弹，由实现自己去找。
//

import Foundation
import Observation

// MARK: - 快照的存放处

/// 一个服务的快照放在这儿。**可观察**（SwiftUI 视图读 `snapshot` 就会跟着刷新），而且每换一次当场通知 `onPublish`
/// （`SubscriptionCenter` 靠它同步那一份任何线程都能读的「能不能联网」，见 `SubscriptionGate`）。
/// 实现方**只许经 `publish(_:)` 改快照** —— 所以没有「改了忘了通知」这回事。
@Observable @MainActor
final class SubscriptionSnapshotStore {

    private(set) var snapshot: SubscriptionSnapshot
    /// 快照每换一次当场调一次（同步、在主线程）。归 `SubscriptionCenter.install` 设，实现方别动。
    @ObservationIgnored var onPublish: (@MainActor (SubscriptionSnapshot) -> Void)?

    init(_ initial: SubscriptionSnapshot = .notLoaded) {
        snapshot = initial
    }

    /// 换成新的一张。和现在一样就什么都不做（不惊动视图）。
    func publish(_ next: SubscriptionSnapshot) {
        guard next != snapshot else { return }
        snapshot = next
        onPublish?(next)
    }
}

// MARK: - 动作的结果

/// 购买的五种结果（对着稿图 §3.19「订阅页上的纸条」表）。
enum SubscriptionPurchaseResult: Hashable, Sendable {
    /// 订上了：快照已经换成新的（首月免费中 / 订阅中）。→ 101 / 123。
    case subscribed
    /// 用户自己在苹果的弹层上关了。→ 什么都不说。
    case userCancelled
    /// 等批准（家长批准、银行验证）：还没扣钱；批了之后快照自己会变。→ WAITING 纸条。
    case pending
    /// 没过。→ NOT DONE 纸条（原因见 `SubscriptionPurchaseFailure`：⚠️ 苹果给不出「卡过期 / 余额不够」这一级的原因）。
    case failed(SubscriptionPurchaseFailure)
    /// 连不上 App Store（或商品没取到，没法买）。→ OFFLINE 纸条。
    case storeUnavailable
}

/// 没订成时苹果给的原因。StoreKit 2 只分得出下面这几种；付款被拒的具体原因（卡过期、余额不够）在苹果自己的弹层里说，⛔ 不回给 App。
struct SubscriptionPurchaseFailure: Hashable, Sendable {
    enum Reason: String, Hashable, Sendable {
        /// 这台设备 / 这个账户不许购买（`Product.PurchaseError.purchaseNotAllowed`：屏幕使用时间的限制等）。
        case notAllowed
        /// 商品现在买不了（`Product.PurchaseError.productUnavailable`）。
        case productUnavailable
        /// 这个地区的商店不卖（`StoreKitError.notAvailableInStorefront`）。
        case notAvailableInStorefront
        /// 这个人用不了这次的优惠（`Product.PurchaseError.ineligibleForOffer`）。
        case ineligibleForOffer
        /// 苹果回了一笔交易，但签名验不过（`VerificationResult.unverified`）：不算订上。
        case unverified
        /// 别的（`StoreKitError.unknown` / `.systemError` 等）。
        case unknown
    }

    var reason: Reason
    /// 系统给的那句说明（`LocalizedError.errorDescription`）。⚠️ 跟**系统**语言走，不跟 App 的语言；可能没有。
    var appleText: String?

    init(_ reason: Reason, appleText: String? = nil) {
        self.reason = reason
        self.appleText = appleText
    }
}

/// 恢复购买的结果（`AppStore.sync()` 之后看快照）。
enum SubscriptionRestoreResult: Hashable, Sendable {
    /// 找到了，而且现在订着（`cloudEntitled`）：快照已经换成新的。→「订阅恢复了 · 能用到 …」。
    case restored
    /// 这个 Apple 账户下没有**还有效的**订阅（从来没有、或早就到期了 —— 后一种快照会变成 `expired`）。→ NOT FOUND 纸条。
    case notFound
    /// 用户在苹果要密码那一步关了。→ 什么都不说。
    case userCancelled
    /// 连不上 App Store。→ OFFLINE 纸条。
    case storeUnavailable
}

/// 兑换优惠码的结果（苹果的兑换弹层；App 没有自己的输入框，F8-40）。
enum SubscriptionRedeemResult: Hashable, Sendable {
    /// 兑成了：快照已经换成新的（没订的人 = 订上了，→ 123；已经在订的人 = 优惠排到下一次续订，→ 125）。
    case redeemed
    /// 弹层关了、没兑成（码无效 / 过期 / 不适用都是苹果那一层自己说）。→ 什么都不说，价钱不动。
    case dismissed
    /// 弹层开不了（连不上、没有窗口可弹）。
    case unavailable
}

// MARK: - 给转发服务的凭据

/// 苹果签名的订阅凭据（单元 R1：建会话时带给转发服务，服务器验签名、再去苹果查，RULINGS F8-46 第 2 层）。
struct SubscriptionCredentials: Hashable, Sendable {
    enum Environment: String, Hashable, Sendable {
        case production, sandbox
        /// 本地 StoreKit 配置文件造的交易（Xcode 签的，不是苹果签的：服务器验不了，只有开发旁路认）。
        case xcode
        /// SDK 以后多出来的别的值。
        case other
    }

    /// 当前订阅那一笔交易的 JWS（`Status.transaction.jwsRepresentation`）。
    var transactionJWS: String
    /// 续订信息的 JWS（`Status.renewalInfo.jwsRepresentation`）；没有 = nil。
    var renewalInfoJWS: String?
    /// 原始交易号（十进制串；服务器拿它去 App Store Server API 查、把会话票绑在它上面）。
    var originalTransactionID: String
    var environment: Environment
}

// MARK: - 协议

/// 订阅服务。全部在主线程。`snapshot` 可观察（经 `store`）。
///
/// 实现方的规矩：
/// · 快照只经 `store.publish(_:)` 改；每个动作**回来之前**先把快照换成新的（调用方拿到结果时读到的就是之后的样子）；
/// · 动作不抛错：StoreKit 的错在实现里分好类，照上面的结果枚举回；
/// · 动作可以重入（上一个还没回来又来一个）：实现自己排队或让后来的那个当场回「没成」那一档，⛔ 不崩。
@MainActor
protocol SubscriptionService: AnyObject {

    /// 快照的存放处。
    var store: SubscriptionSnapshotStore { get }

    /// 重新取一遍（商品与价钱、还能不能用首月免费、订阅状态、扣款记录），换快照。启动时、回前台时、苹果的弹层收起之后调。
    func refresh() async

    /// 买那一件商品（`SubscriptionProduct.monthlyID`）。苹果的确认弹层由系统弹；首月免费用不用得上由苹果按这个账户定。
    func purchase() async -> SubscriptionPurchaseResult

    /// 恢复购买（`AppStore.sync()`，可能要用户输 Apple 账户密码）。
    func restore() async -> SubscriptionRestoreResult

    /// 开苹果的管理订阅弹层（取消订阅 / 继续订 / 更新付款方式都在那一层里办）。弹层收起之后刷新快照再回来。
    /// 返回 false = 弹层没开成。
    @discardableResult
    func showManageSubscriptions() async -> Bool

    /// 开苹果的兑换优惠码弹层。
    func redeemOfferCode() async -> SubscriptionRedeemResult

    /// 取苹果签名的订阅凭据。**现在订着（`cloudEntitled`）而且本机验签通过才给**；否则 nil（R1：拿不到就不建会话、不发请求）。
    func credentials() async -> SubscriptionCredentials?
}

extension SubscriptionService {
    /// 当前快照（= `store.snapshot`；在 SwiftUI 视图里读会被跟踪）。
    var snapshot: SubscriptionSnapshot { store.snapshot }
}

// MARK: - 占位实现

/// 生产里的占位（S1 合流之前）：永远没订过、价钱没取到；买不了、恢复不了、弹层开不了、没有凭据。
/// ⛔ 不调 StoreKit。S1 把 `SubscriptionLaunch.makeService()` 里那一行换成真的之后，这个类型可以删。
@MainActor
final class PlaceholderSubscriptionService: SubscriptionService {

    let store = SubscriptionSnapshotStore(.notLoaded)

    init() {}

    /// 取过一次就说「没取到」（界面：黑块大数「—」+ OFFLINE 纸条），不停在「正在取」。
    func refresh() async {
        var next = store.snapshot
        next.catalog = .unreachable
        store.publish(next)
    }
    func purchase() async -> SubscriptionPurchaseResult { .storeUnavailable }
    func restore() async -> SubscriptionRestoreResult { .storeUnavailable }
    @discardableResult func showManageSubscriptions() async -> Bool { false }
    func redeemOfferCode() async -> SubscriptionRedeemResult { .unavailable }
    func credentials() async -> SubscriptionCredentials? { nil }
}
