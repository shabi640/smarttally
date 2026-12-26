//
//  S1StoreKitServiceTests.swift
//  financeTests · v7 第三轮 · 单元 S1 —— 真的 StoreKit 2：`StoreKitSubscriptionService` 对着本地 StoreKit 配置文件跑
//
//  用 `StoreKitTest` 的 `SKTestSession` + 同目录的 `SmartTallySubscription.storekit`（一个订阅群组、月付 £2.99、首月免费的推介优惠、
//  优惠码 STREET50 = 3 个月每月 £1.49），在模拟器里把状态表逐档造出来，每一档对快照逐字段断言。
//  ⛔ 不碰 App Store Connect、不碰任何真实的苹果账号 / 沙盒账号 / 付款方式，不连外网：交易全是 Xcode 本地签的（`environment == .xcode`）。
//
//  本机（Xcode 27.2 · `scripts/v7/sim.env` 那台 iOS 27.2 模拟器 · `xcodebuild test`）量到、这里钉着的行为：
//  · 单测宿主里 `Product.purchase(confirmIn:)` 不弹任何东西、直接回结果（`disableDialogs = true`）；
//  · `SKTestSession` 的取消 / 到期 / 退款 / 批准要过一小会儿才反映到 `SubscriptionInfo.status` ⇒ 一律轮询着等（`settle`）；
//  · 扣款没成时它会先造出「没扣成的那一笔」交易（真的 App Store 不会）；等批准中它给一份「到期」而到期日在将来的状态；
//  · `Transaction.all(for:)` 每一次续订各一笔；优惠码的 `offer.id` = 配置文件里那条优惠的 `offerID`。
//  这里造不出来的（没在真 StoreKit 上验过的）：家人共享、验签不过、苹果的管理订阅弹层与兑换弹层（要人按）、涨价同意、
//  「订着 → 直接到期」（`expireSubscription` 在订着的状态下本机 6 秒内没生效，所以到期用「过去买的、当场取消」造）。清单见 S1-NOTES。
//

import Testing
import Foundation
import SwiftData
import StoreKit
import StoreKitTest
import UserNotifications
@testable import finance

@Suite(.v7Serial) @MainActor
struct S1StoreKitServiceTests {

    private static let productID = SubscriptionProduct.monthlyID

    private final class Token {}
    private final class Box<T>: @unchecked Sendable { var value: T? }

    private func makeSession(file: String = #filePath) throws -> SKTestSession {
        let name = "SmartTallySubscription"
        let url = Bundle(for: Token.self).url(forResource: name, withExtension: "storekit")
            ?? URL(fileURLWithPath: file).deletingLastPathComponent().appendingPathComponent("\(name).storekit")
        let session = try SKTestSession(contentsOf: url)
        session.resetToDefaultState()
        session.clearTransactions()
        session.disableDialogs = true
        return session
    }

    /// 反复重取，直到快照满足条件（或等够了）。条件一满足就回，等的上限只在出事时才用得到。
    /// 上限 20 秒（原来 8 秒，总控 2026-11-12 放宽）：并在大趟里跑时本机的 StoreKit 测试服务慢，「退款」「等批准」两条 8 秒内没等到过
    ///（S4-NOTES ⑥：13:20 那一趟 41 个套件里红了 2 条，单跑不红）。
    private func settle(_ service: StoreKitSubscriptionService, seconds: Double = 20,
                        until done: (SubscriptionSnapshot) -> Bool) async -> SubscriptionSnapshot {
        let deadline = Date().addingTimeInterval(seconds)
        while true {
            await service.refresh()
            if done(service.snapshot) || Date() > deadline { return service.snapshot }
            try? await Task.sleep(nanoseconds: 150_000_000)
        }
    }

    /// 最多等 `seconds` 秒；超时回 nil（免得一张没人按的系统弹层把整台模拟器占住）。
    private func timed<T>(_ seconds: Double = 30, _ op: @escaping @MainActor () async -> T) async -> T? {
        let box = Box<T>()
        Task { @MainActor in box.value = await op() }
        let deadline = Date().addingTimeInterval(seconds)
        while box.value == nil, Date() < deadline { try? await Task.sleep(nanoseconds: 50_000_000) }
        return box.value
    }

    private func lastID(_ session: SKTestSession) throws -> UInt {
        try #require(session.allTransactions().last).identifier
    }

    /// 订了三期的人：买（首月免费）+ 强制续两期。⚠️ 不用「过去买的、续到现在」（`.purchaseDate(_:renewalBehavior: .renewUntilNow)`）：
    /// 它是一笔一笔慢慢补出来的，本机三趟里有两趟 8 秒内没补齐（量到的）。
    private func threePeriods(_ session: SKTestSession, _ service: StoreKitSubscriptionService) async throws -> SubscriptionSnapshot {
        _ = try await session.buyProduct(identifier: Self.productID)
        _ = await settle(service) { $0.state == .trial }
        try session.forceRenewalOfSubscription(productIdentifier: Self.productID)
        try session.forceRenewalOfSubscription(productIdentifier: Self.productID)
        return await settle(service) { $0.charges.count == 3 && $0.totalPaid?.display == "£5.98" }
    }

    private func daysAgo(_ days: Int) -> Date { Calendar.current.date(byAdding: .day, value: -days, to: Date())! }

    private func isJWS(_ text: String?) -> Bool { (text?.split(separator: ".").count ?? 0) == 3 }

    // MARK: - 没订过 · 商品与价钱

    @Test func neverSubscribedShowsThePriceFromStoreKit() async throws {
        let session = try makeSession()
        defer { session.clearTransactions() }
        let service = StoreKitSubscriptionService(listens: false)
        #expect(service.snapshot == .notLoaded)                          // 建出来不碰 StoreKit
        #expect(service.snapshot.catalog == .pending)
        await service.refresh()
        let s = service.snapshot
        #expect(s.state == .never)
        #expect(s.cloudEntitled == false)
        #expect(s.catalog == .ready)
        #expect(s.price?.display == "£2.99")                             // 屏上的价钱 = StoreKit 给的本地化写法（F8-33）
        #expect(s.price?.amount == Decimal(string: "2.99"))
        #expect(s.price?.currencyCode == "GBP")
        #expect(s.intro == SubscriptionIntro(mode: .freeTrial, price: SubscriptionPrice(amount: 0, currencyCode: "GBP", display: "£0.00"),
                                             unit: .month, value: 1, count: 1))   // 首月免费 = 推介优惠
        #expect(s.introEligible == true)
        #expect(s.period == nil)
        #expect(s.charges.isEmpty)
        #expect(s.totalPaid == nil)
        #expect(s.lapse == nil)
        #expect(s.reminder == nil)
        #expect(s.projection(now: Date())?.usesIntro == true)
        #expect(s.projection(now: Date())?.dueToday.display == "£0.00")
        #expect(s.inconsistencies.isEmpty)
        #expect(await service.credentials() == nil)                      // 没订：没有凭据
    }

    // MARK: - 首月免费 → 续订

    @Test func purchaseStartsTheFreeMonthThenRenews() async throws {
        let session = try makeSession()
        defer { session.clearTransactions() }
        let service = StoreKitSubscriptionService(listens: false)
        let result = await timed { await service.purchase() }
        #expect(result == .subscribed)
        var s = service.snapshot                                         // 动作回来时快照已经是新的
        #expect(s.state == .trial)
        #expect(s.cloudEntitled)
        #expect(s.autoRenews)
        #expect(s.introEligible == false)
        let period = try #require(s.period)
        #expect(period.kind == .freeTrial)
        #expect(period.paid?.display == "£0.00")
        #expect(abs(period.start.timeIntervalSinceNow) < 120)
        #expect(period.end == Calendar.current.date(byAdding: .month, value: 1, to: period.start))   // 免费一个月
        #expect(s.nextCharge?.date == period.end)                        // 第一次扣款那天
        #expect(s.nextCharge?.price?.display == "£2.99")
        #expect(s.since == period.start)
        #expect(s.charges.count == 1)
        #expect(s.charges.first?.kind == .freeTrial)
        #expect(s.charges.first?.amount?.amount == 0)
        #expect(s.totalPaid?.display == "£0.00")
        #expect(s.offer == nil)
        #expect(s.lapse == nil)
        #expect(s.isFamilyShared == false)
        #expect(s.inconsistencies.isEmpty)
        // 提醒：第一次扣款前 3 天的上午 10 点（稿图 108 / 109）。
        let reminder = try #require(s.reminder)
        #expect(reminder.kind == .trialEnding)
        #expect(reminder.eventDate == period.end)
        #expect(reminder.fireDate == SubscriptionReminder.fireDate(before: period.end))
        #expect(reminder.price?.display == "£2.99")
        let request = try #require(NotificationEngine.subscriptionReminderRequest(s, now: Date(), lang: "en"))
        #expect(request.identifier == reminder.id)
        #expect(request.content.body.contains("£2.99"))
        // 凭据：苹果（这里是 Xcode）签的两份 JWS + 原始交易号；本地配置文件造的 = `xcode`，服务器只在开发旁路下认。
        let credentials = try #require(await service.credentials())
        #expect(credentials.environment == .xcode)
        #expect(isJWS(credentials.transactionJWS))
        #expect(isJWS(credentials.renewalInfoJWS))
        #expect(credentials.originalTransactionID == s.charges.last?.id)

        // 续两期：每一次续订各一笔扣款记录，新的在前。
        try session.forceRenewalOfSubscription(productIdentifier: Self.productID)
        try session.forceRenewalOfSubscription(productIdentifier: Self.productID)
        s = await settle(service) { $0.charges.count == 3 }
        #expect(s.state == .active)
        #expect(s.charges.map(\.kind) == [.standard, .standard, .freeTrial])
        #expect(s.charges.map { $0.amount?.display } == ["£2.99", "£2.99", "£0.00"])
        #expect(s.totalPaid?.display == "£5.98")
        #expect(s.period?.kind == .standard)
        #expect(s.period?.paid?.display == "£2.99")
        #expect(s.nextCharge?.price?.display == "£2.99")
        #expect(s.since == period.start)                                 // 这一段订阅从哪天起：不随续订变
        #expect(s.reminder == nil)                                       // 平常订着：没有要提醒的事
        #expect(s.inconsistencies.isEmpty)
        // 续订之后凭据换成新一期那一笔（服务器不收已过期的旧凭据）；原始交易号不变，而且和 JWS 里写的一致。
        let renewed = try #require(await service.credentials())
        #expect(renewed.transactionJWS != credentials.transactionJWS)
        #expect(renewed.originalTransactionID == credentials.originalTransactionID)
        let payload = try #require(jwsPayload(renewed.transactionJWS))
        #expect(payload["transactionId"] as? String == s.charges.first?.id)
        #expect(payload["originalTransactionId"] as? String == renewed.originalTransactionID)
        #expect((payload["expiresDate"] as? Double ?? 0) / 1000 > Date().timeIntervalSince1970)   // 新一期：还没到期
        #expect(await service.credentials() == renewed)                  // 再问一遍：还是缓存着的那一份
    }

    /// 取了又取、同时来好几个：谁回来，读到的都是他来之后取的那一遍（转发层在服务器回「订阅不对」之后就这么用）。
    @Test func refreshIsReentrantAndReturnsWithTheNewSnapshot() async throws {
        let session = try makeSession()
        defer { session.clearTransactions() }
        let service = StoreKitSubscriptionService(listens: false)
        let center = SubscriptionCenter(service: service)
        _ = try await session.buyProduct(identifier: Self.productID)
        _ = await settle(service) { $0.state == .trial }
        #expect(await service.credentials() != nil)
        try session.refundTransaction(identifier: try lastID(session))
        try? await Task.sleep(nanoseconds: 1_000_000_000)                // 等退款落到 StoreKit（本机约 0.2 秒）
        async let a: Void = service.refresh()
        async let b: Void = service.refresh()
        async let c: Void = service.refresh()
        _ = await (a, b, c)
        #expect(service.snapshot.state == .revoked)                      // 三个都回来了，快照已经是新的
        #expect(center.snapshot.cloudEntitled == false)
        #expect(await service.credentials() == nil)                      // 凭据跟着快照走：没在订就没有
    }

    private func jwsPayload(_ jws: String) -> [String: Any]? {
        let parts = jws.split(separator: ".")
        guard parts.count == 3 else { return nil }
        var base64 = parts[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while base64.count % 4 != 0 { base64 += "=" }
        guard let data = Data(base64Encoded: base64) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    // MARK: - 取消 / 继续订

    @Test func cancellingKeepsAccessUntilThePeriodEnds() async throws {
        let session = try makeSession()
        defer { session.clearTransactions() }
        let service = StoreKitSubscriptionService(listens: false)
        _ = try await session.buyProduct(identifier: Self.productID)
        var s = await settle(service) { $0.state == .trial }
        let end = try #require(s.period?.end)
        try session.disableAutoRenewForTransaction(identifier: try lastID(session))
        s = await settle(service) { $0.state == .cancelled }
        #expect(s.state == .cancelled)                                   // 免费期里取消的也是这一档
        #expect(s.period?.kind == .freeTrial)
        #expect(s.cloudEntitled)                                         // 照样用到当期结束
        #expect(s.autoRenews == false)
        #expect(s.nextCharge == nil)                                     // 之后不扣钱
        #expect(s.period?.end == end)
        #expect(s.reminder?.kind == .accessEnding)
        #expect(NotificationEngine.subscriptionReminderRequest(s, now: Date()) == nil)   // 已取消的：只有纸条，不发通知
        #expect(s.lapse == nil)
        #expect(s.inconsistencies.isEmpty)
        #expect(await service.credentials() != nil)
        try session.enableAutoRenewForTransaction(identifier: try lastID(session))     // 继续订
        s = await settle(service) { $0.state == .trial }
        #expect(s.state == .trial)
        #expect(s.autoRenews)
        #expect(s.nextCharge?.date == end)
    }

    // MARK: - 到期（取消后到期）

    @Test func expiredAfterCancellingLapsesOnceAndRestoreFindsNothing() async throws {
        let session = try makeSession()
        defer { session.clearTransactions() }
        let service = StoreKitSubscriptionService(listens: false)
        // 100 天前买的、当场取消：免费的那一个月早就过了。
        _ = try await session.buyProduct(identifier: Self.productID,
                                         options: [.purchaseDate(daysAgo(100), renewalBehavior: .cancelImmediately)])
        let s = await settle(service) { $0.state == .expired }
        #expect(s.state == .expired)
        #expect(s.cloudEntitled == false)
        #expect(s.autoRenews == false)
        #expect(s.nextCharge == nil)
        let period = try #require(s.period)
        #expect(period.end < Date())
        let lapse = try #require(s.lapse)
        #expect(lapse.reason == .cancelled)
        #expect(lapse.periodEnd == period.end)                           // 「哪一次到期」认最后那一期到的那天
        #expect(lapse.date == period.end)                                // 纸条上印的那一天
        #expect(s.charges.count == 1)
        #expect(s.inconsistencies.isEmpty)
        #expect(await service.credentials() == nil)
        // 到期纸条：出一次，叉掉不再出；同一次到期再取多少遍都还是那一次。
        let center = SubscriptionCenter(service: service)
        #expect(center.lapseNote?.id == lapse.id)
        center.dismissLapseNote()
        await service.refresh()
        #expect(center.lapseNote == nil)
        #expect(service.snapshot.lapse?.id == lapse.id)
        // 恢复购买：账户下没有还有效的订阅。
        #expect(await timed { await service.restore() } == .notFound)
        // 「到期之后重新订」本机造不出来（对这种「过去买的、已到期」的订阅再买，SKTestSession 把旧的那一笔当成功回来、
        // 状态照旧是到期，量到的），这里不走那一步；实现里遇到那种回法回「没订成」。
    }

    // MARK: - 扣款没成：宽限期 / 重试期 / 修好 / 宽限期里到期

    @Test func billingFailureWithGraceKeepsTheKeeperOnline() async throws {
        let session = try makeSession()
        defer { session.clearTransactions() }
        let service = StoreKitSubscriptionService(listens: false)
        _ = try await session.buyProduct(identifier: Self.productID)
        _ = await settle(service) { $0.state == .trial }
        session.billingGracePeriodIsEnabled = true
        session.shouldEnterBillingRetryOnRenewal = true
        try session.forceRenewalOfSubscription(productIdentifier: Self.productID)
        var s = await settle(service) { $0.state == .gracePeriod }
        #expect(s.state == .gracePeriod)
        #expect(s.cloudEntitled)                                         // 宽限期照常能用
        let grace = try #require(s.graceUntil)
        #expect(grace > Date())
        #expect(s.autoRenews)
        #expect(abs((s.nextCharge?.date ?? .distantPast).timeIntervalSinceNow) < 120)   // 没扣成的那一笔：本来该今天扣
        #expect(s.nextCharge?.price?.display == "£2.99")
        #expect(s.lapse == nil)
        #expect(s.reminder == nil)
        #expect(s.inconsistencies.isEmpty)
        #expect(await service.credentials() != nil)
        // 宽限期里到期（没扣成、苹果不再等）：联网停，纸条上印的是宽限期截止那天。
        // ⚠️ `expireSubscription` 在本机不稳（探针里 0.2 秒生效，整套跑时 8 秒没生效）：没生效就记成已知的间歇问题，不算红；
        // 这条路的算法另有纯函数测试钉着（`S1SnapshotBuilderTests.lapseIdentityIsThePeriodEnd`）。
        try session.expireSubscription(productIdentifier: Self.productID)
        s = await settle(service) { $0.state == .expired }
        let expired = s
        withKnownIssue("SKTestSession.expireSubscription 在本机有时不生效", isIntermittent: true) {
            #expect(expired.state == .expired)
            #expect(expired.cloudEntitled == false)
            #expect(expired.lapse?.reason == .billing)
            #expect(expired.lapse?.date == grace)
            #expect(expired.graceUntil == nil)
            #expect(expired.inconsistencies.isEmpty)
        }
    }

    @Test func billingRetryWithoutGraceStopsTheKeeperUntilResolved() async throws {
        let session = try makeSession()
        defer { session.clearTransactions() }
        let service = StoreKitSubscriptionService(listens: false)
        _ = try await session.buyProduct(identifier: Self.productID)
        _ = await settle(service) { $0.state == .trial }
        session.billingGracePeriodIsEnabled = false
        session.shouldEnterBillingRetryOnRenewal = true
        try session.forceRenewalOfSubscription(productIdentifier: Self.productID)
        var s = await settle(service) { $0.state == .billingRetry }
        #expect(s.state == .billingRetry)
        #expect(s.cloudEntitled == false)                                // 过了宽限期（这里是压根没有）：联网停
        #expect(s.autoRenews)                                            // 苹果还在重试
        #expect(s.graceUntil == nil)
        let lapse = try #require(s.lapse)
        #expect(lapse.reason == .billing)
        #expect(abs(lapse.date.timeIntervalSinceNow) < 120)              // 停在本来该扣的那天
        #expect(lapse.periodEnd == s.nextCharge?.date)
        #expect(s.inconsistencies.isEmpty)
        #expect(await service.credentials() == nil)
        // 付款方式修好了：回到订阅中，那一次翻篇。
        try session.resolveIssueForTransaction(identifier: try lastID(session))
        s = await settle(service) { $0.state == .active }
        #expect(s.state == .active)
        #expect(s.cloudEntitled)
        #expect(s.lapse == nil)
        #expect(s.charges.first?.amount?.display == "£2.99")
        #expect(s.inconsistencies.isEmpty)
    }

    // MARK: - 退款

    @Test func refundRevokesAndIsNotCountedAsPaid() async throws {
        let session = try makeSession()
        defer { session.clearTransactions() }
        let service = StoreKitSubscriptionService(listens: false)
        var s = try await threePeriods(session, service)                 // 免费一个月 + 两笔 £2.99
        #expect(s.state == .active)
        #expect(s.charges.count == 3)
        #expect(s.totalPaid?.display == "£5.98")
        let periodEnd = try #require(s.period?.end)
        try session.refundTransaction(identifier: try lastID(session))
        s = await settle(service) { $0.state == .revoked }
        #expect(s.state == .revoked)
        #expect(s.cloudEntitled == false)
        #expect(s.charges.first?.refunded == true)
        #expect(s.charges.dropFirst().allSatisfy { !$0.refunded })
        #expect(s.totalPaid?.display == "£2.99")                         // 退了的不算
        let lapse = try #require(s.lapse)
        #expect(lapse.reason == .refunded)
        #expect(lapse.periodEnd == periodEnd)
        #expect(abs(lapse.date.timeIntervalSinceNow) < 120)              // 联网停在撤销那天
        #expect(s.nextCharge == nil)
        #expect(s.inconsistencies.isEmpty)
        #expect(await service.credentials() == nil)
    }

    // MARK: - 优惠码（StoreKitTest 的 `.codeOffer`；真的兑换走苹果的弹层）

    @Test func offerCodeForANewSubscriberCountsDownToTheStandardPrice() async throws {
        let session = try makeSession()
        defer { session.clearTransactions() }
        let service = StoreKitSubscriptionService(listens: false)
        _ = try await session.buyProduct(identifier: Self.productID, options: [.codeOffer(referenceName: "STREET50-3M")])
        var s = await settle(service) { $0.offer != nil }
        #expect(s.state == .active)                                      // 用了码：这次不叠首月免费（配置如此）
        #expect(s.isOnOffer)
        #expect(s.period?.kind == .offer)
        #expect(s.period?.paid?.display == "£1.49")                      // 今天扣第一笔 £1.49
        var offer = try #require(s.offer)
        #expect(offer.source == .code)
        #expect(offer.id == "STREET50-3M")                               // 量到的：= 配置文件里那条优惠的 referenceName（不是 offerID "STREET50"）
        #expect(offer.label == "STREET50")                               // 码名靠小表（调试构建里有这一条）
        #expect(offer.mode == .payAsYouGo)
        #expect(offer.timing == .current)
        #expect(offer.price?.display == "£1.49")
        #expect(offer.periodsTotal == 3)
        #expect(offer.periodsLeft == 2)
        #expect(s.nextCharge?.price?.display == "£1.49")
        #expect(s.charges.first?.offerID == "STREET50-3M")
        #expect(s.charges.first?.kind == .offer)
        #expect(s.inconsistencies.isEmpty)
        // 第三个优惠期：续订信息不再带优惠、下次扣标准价 ⇒ 下次续订那天回到原价，提前 3 天提醒。
        try session.forceRenewalOfSubscription(productIdentifier: Self.productID)
        try session.forceRenewalOfSubscription(productIdentifier: Self.productID)
        s = await settle(service) { $0.charges.count == 3 }
        offer = try #require(s.offer)
        #expect(offer.periodsLeft == 0)
        #expect(s.nextCharge?.price?.display == "£2.99")
        #expect(offer.endsAt == s.nextCharge?.date)
        #expect(s.totalPaid?.display == "£4.47")
        #expect(s.reminder?.kind == .offerEnding)
        #expect(s.reminder?.eventDate == s.nextCharge?.date)
        #expect(s.reminder?.price?.display == "£2.99")
        #expect(s.inconsistencies.isEmpty)
        // 回到原价。
        try session.forceRenewalOfSubscription(productIdentifier: Self.productID)
        s = await settle(service) { $0.charges.count == 4 }
        #expect(s.offer == nil)
        #expect(s.isOnOffer == false)
        #expect(s.period?.kind == .standard)
        #expect(s.charges.first?.amount?.display == "£2.99")
        #expect(s.totalPaid?.display == "£7.46")
        #expect(s.reminder == nil)
    }

    @Test func offerCodeForAnExistingSubscriberStartsAtTheNextRenewal() async throws {
        let session = try makeSession()
        defer { session.clearTransactions() }
        let service = StoreKitSubscriptionService(listens: false)
        let before = try await threePeriods(session, service)            // 已经在订的人：免费一个月 + 两笔 £2.99
        #expect(before.totalPaid?.display == "£5.98")
        _ = try await session.buyProduct(identifier: Self.productID, options: [.codeOffer(referenceName: "STREET50-3M")])
        let s = await settle(service) { $0.offer != nil }
        let offer = try #require(s.offer)
        #expect(offer.timing == .nextRenewal)                            // 稿图 124 / 125：从下一次续订起
        #expect(offer.id == "STREET50-3M")
        #expect(offer.label == "STREET50")
        #expect(offer.price?.display == "£1.49")
        #expect(offer.periodsTotal == 3)
        #expect(offer.periodsLeft == 3)
        #expect(s.nextCharge?.price?.display == "£1.49")                 // 最大的数 = 下一次要扣的数
        #expect(s.nextCharge?.date == before.nextCharge?.date)
        #expect(s.period?.kind == .standard)                             // 这一期还是原价扣的
        #expect(s.charges.count == 3)                                    // 兑码本身没有多一笔扣款
        #expect(s.totalPaid == before.totalPaid)
        #expect(offer.endsAt == Calendar.current.date(byAdding: .month, value: 3, to: try #require(s.nextCharge?.date)))
        #expect(s.isOnOffer)
        #expect(s.inconsistencies.isEmpty)
    }

    // MARK: - 等批准

    @Test func askToBuyIsPendingThenArrivesOnItsOwn() async throws {
        let session = try makeSession()
        defer { session.askToBuyEnabled = false; session.clearTransactions() }
        session.askToBuyEnabled = true
        let service = StoreKitSubscriptionService(listens: false)
        #expect(await timed { await service.purchase() } == .pending)    // WAITING：还没扣钱
        var s = service.snapshot
        #expect(s.cloudEntitled == false)
        #expect(s.state == .never)                                       // 还没批：不算订过，也不出「到期了」的纸条
        #expect(s.lapse == nil)
        #expect(s.charges.isEmpty)
        #expect(await service.credentials() == nil)
        try session.approveAskToBuyTransaction(identifier: try lastID(session))
        s = await settle(service) { $0.cloudEntitled }
        #expect(s.state == .trial)                                       // 批了自动订上
        #expect(s.inconsistencies.isEmpty)
    }

    // MARK: - 订阅页上的纸条表（契约 §4.3）

    @Test func storeUnreachableWritesNoPrice() async throws {
        let session = try makeSession()
        defer { session.clearTransactions() }
        let service = StoreKitSubscriptionService(listens: false)
        try await session.setSimulatedError(.generic(.networkError(URLError(.notConnectedToInternet))), forAPI: .loadProducts)
        await service.refresh()
        #expect(service.snapshot.catalog == .unreachable)                // OFFLINE：黑块大数「—」
        #expect(service.snapshot.price == nil)                           // 取到之前不写数
        #expect(service.snapshot.intro == nil)
        #expect(service.snapshot.projection(now: Date()) == nil)
        #expect(await timed { await service.purchase() } == .storeUnavailable)
        try await session.setSimulatedError(nil, forAPI: .loadProducts)
        await service.refresh()
        #expect(service.snapshot.catalog == .ready)
        #expect(service.snapshot.price?.display == "£2.99")
    }

    @Test func purchaseFailuresLandOnTheRightNote() async throws {
        let session = try makeSession()
        defer { session.clearTransactions() }
        let service = StoreKitSubscriptionService(listens: false)
        await service.refresh()
        func attempt(_ error: SKTestFailures.Purchase) async throws -> SubscriptionPurchaseResult? {
            try await session.setSimulatedError(error, forAPI: .purchase)
            return await timed { await service.purchase() }
        }
        func reason(_ result: SubscriptionPurchaseResult?) -> SubscriptionPurchaseFailure.Reason? {
            if case .failed(let failure)? = result { return failure.reason }
            return nil
        }
        #expect(try await attempt(.generic(.userCancelled)) == .userCancelled)                            // 按了 ✕：什么都不说
        #expect(try await attempt(.generic(.networkError(URLError(.notConnectedToInternet)))) == .storeUnavailable)   // OFFLINE
        #expect(reason(try await attempt(.purchase(.purchaseNotAllowed))) == .notAllowed)                 // NOT DONE
        #expect(reason(try await attempt(.purchase(.productUnavailable))) == .productUnavailable)
        #expect(reason(try await attempt(.generic(.notAvailableInStorefront))) == .notAvailableInStorefront)
        let unknown = try await attempt(.generic(.unknown))
        #expect(reason(unknown) == .unknown)
        if case .failed(let failure)? = unknown { #expect(failure.appleText?.isEmpty == false) }          // 系统给的那句带得出来
        #expect(service.snapshot.state == .never)                                                         // 没订成：快照不动，没扣钱
        #expect(service.snapshot.charges.isEmpty)
        try await session.setSimulatedError(nil, forAPI: .purchase)
        #expect(await timed { await service.purchase() } == .subscribed)                                  // 再试一次：订上了
    }

    @Test func restoreResults() async throws {
        let session = try makeSession()
        defer { session.clearTransactions() }
        let service = StoreKitSubscriptionService(listens: false)
        try await session.setSimulatedError(.generic(.networkError(URLError(.notConnectedToInternet))), forAPI: .appStoreSync)
        #expect(await timed { await service.restore() } == .storeUnavailable)
        try await session.setSimulatedError(.generic(.userCancelled), forAPI: .appStoreSync)
        #expect(await timed { await service.restore() } == .userCancelled)
        try await session.setSimulatedError(nil, forAPI: .appStoreSync)
        #expect(await timed { await service.restore() } == .notFound)    // NOT FOUND
        _ = try await session.buyProduct(identifier: Self.productID)
        #expect(await timed { await service.restore() } == .restored)    // 找到了，而且现在订着
        #expect(service.snapshot.cloudEntitled)
    }

    // MARK: - 状态一时问不到

    /// 本机量到：给 `.subscriptionStatus` 设模拟错误时 `status(for:)` **不抛错**，只是什么都不给（交易记录也是空的）——
    /// 和「这个账户没订过」分不出来，所以这时是「没订」（宁可不联网）、没有凭据；错误撤掉、再取一遍就回来。
    /// ⚠️ 真抛错的那条路（留着上一次问到的）本地造不出来，没有测试；见 S1-NOTES ⑤。
    @Test func whenStoreKitGivesNothingTheKeeperStaysOfflineUntilItAnswersAgain() async throws {
        let session = try makeSession()
        defer { session.clearTransactions() }
        let service = StoreKitSubscriptionService(listens: false)
        let center = SubscriptionCenter(service: service)
        _ = try await session.buyProduct(identifier: Self.productID)
        let known = await settle(service) { $0.state == .trial }
        let before = await service.credentials()
        #expect(before != nil)
        try await session.setSimulatedError(.generic(.networkError(URLError(.notConnectedToInternet))), forAPI: .subscriptionStatus)
        await service.refresh()
        #expect(service.snapshot.cloudEntitled == false)
        #expect(service.snapshot.state == .never)
        #expect(center.lapseNote == nil)                                 // 不是「到期」：不出那张纸条
        #expect(await service.credentials() == nil)                      // 凭据跟着快照走
        #expect(service.snapshot.price?.display == "£2.99")
        try await session.setSimulatedError(nil, forAPI: .subscriptionStatus)
        await service.refresh()
        #expect(service.snapshot.state == .trial)                        // 苹果又答了：原样回来
        #expect(service.snapshot.charges == known.charges)
        #expect(service.snapshot.nextCharge == known.nextCharge)
        #expect(await service.credentials()?.originalTransactionID == before?.originalTransactionID)
    }

    // MARK: - 真的扣款 → 订阅铺的小票（F8-37，端到端）

    @Test func realChargesBecomeReceiptsInTheSubsShop() async throws {
        let session = try makeSession()
        defer { session.clearTransactions() }
        MockupFixture.apply(settings: ())
        let container = try SharedModelContainer.makeInMemoryContainer()
        let context = ModelContext(container)
        try MockupFixture.seed(into: context, lang: "zh-Hans")
        let prefs = SubscriptionPrefs(defaults: nil)
        let state = SubscriptionLedgerState(defaults: nil)
        func fees() -> [finance.Transaction] {
            ((try? context.fetch(FetchDescriptor<finance.Transaction>())) ?? []).filter { $0.merchant == "Smart Tally 月付" }
        }
        let service = StoreKitSubscriptionService(listens: false)
        await service.refresh()
        SubscriptionLedger.sync(snapshot: service.snapshot, prefs: prefs, state: state, context: context, now: Date(), lang: "zh-Hans")
        #expect(await timed { await service.purchase() } == .subscribed)
        SubscriptionLedger.sync(snapshot: service.snapshot, prefs: prefs, state: state, context: context, now: Date(), lang: "zh-Hans")
        #expect(fees().isEmpty)                                          // 首月 £0 不打
        let bill = try #require(state.billID.flatMap { BillsEngine.bill(id: $0, context: context) })
        #expect(bill.amount == 2.99)
        #expect(bill.nextDueDate == service.snapshot.nextCharge?.date)
        try session.forceRenewalOfSubscription(productIdentifier: Self.productID)
        let s = await settle(service) { $0.charges.count == 2 }
        let made = SubscriptionLedger.sync(snapshot: s, prefs: prefs, state: state, context: context, now: Date(), lang: "zh-Hans")
        #expect(made.count == 1)
        #expect(fees().count == 1)
        #expect(fees().first?.amount == 2.99)
        #expect(fees().first?.category == "Subs")
        #expect(fees().first?.date == s.charges.first?.date)
        #expect(SubscriptionLedger.sync(snapshot: s, prefs: prefs, state: state, context: context, now: Date(), lang: "zh-Hans").isEmpty)
    }
}
