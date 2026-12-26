//
//  ScreenshotCloudReaderTests.swift
//  financeTests · v7 · 截图记账交给掌柜 AI 读：什么时候问、许不许、赛跑、失败怎么退回（`ScreenshotCloudReader`；
//  RULINGS 第 187–201 条 = 题 210–215、490–496、500；方案 §2.1）
//
//  钉的是：
//   ① `covers`：`LedgerIntentError` 的**全部** case 逐个钉住（`expectedCover` 用不带 default 的 switch 穷举，以后加了 case 这里编不过）；
//   ② `cloudPermission` 的顺序：同意 + 卡版本 ≥ 2 + 同意的那一区是美国，三样不都成立 ⇒ 连店面和订阅都不碰；是才现读店面（内地 ⇒ 不许、连订阅都不碰；
//      读不到 ⇒ 照旧往下走），再刷新订阅、再判 `cloudAllowed`；
//   ③ `read`：不许时 `send` 0 次；许的时候请求体就是 `ScreenshotCloudPrompt.request(...)`；超时 / 传输抛错 / 作废 / 抹完金额变了 / 没有金额候选；
//   ④ 面包屑只有结构词（不带错误里的字、金额、商家）；
//   ⑤ 店名单 = 开着的店去掉「其他」（和刷卡定店同一份）。
//
//  不碰网、不碰真模型、不碰真的同意 / 订阅 / 店面存储：许不许的闭包和传输都是手写的假实现。
//  ⚠️ 商家名一律「品类名」的假名，不用真连锁店名。
//

import Testing
import Foundation
import SwiftData
@testable import finance

// MARK: - 小工具

/// 调用记录：几个闭包被谁、按什么顺序调。
private final class RDCallLog: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String] = []

    func add(_ item: String) {
        lock.lock()
        items.append(item)
        lock.unlock()
    }

    var all: [String] {
        lock.lock()
        defer { lock.unlock() }
        return items
    }

    func count(of item: String) -> Int { all.filter { $0 == item }.count }

    func firstIndex(of item: String) -> Int? { all.firstIndex(of: item) }
}

private final class RDFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var v = false

    func set(_ x: Bool) {
        lock.lock()
        v = x
        lock.unlock()
    }

    var value: Bool {
        lock.lock()
        defer { lock.unlock() }
        return v
    }
}

/// 「永不返回、也不理会取消」：`wait()` 一直挂着，直到测试结尾 `release()`。
private final class RDBlocker: @unchecked Sendable {
    private let lock = NSLock()
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var released = false

    func wait() async {
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            lock.lock()
            if released {
                lock.unlock()
                c.resume()
                return
            }
            waiters.append(c)
            lock.unlock()
        }
    }

    func release() {
        lock.lock()
        released = true
        let all = waiters
        waiters = []
        lock.unlock()
        for c in all { c.resume() }
    }
}

private struct RDHangingTransport: AssistantTransport {
    let blocker: RDBlocker

    func send(_ request: AssistantCloudRequest) async throws -> AssistantCloudResponse {
        await blocker.wait()
        throw AssistantTransportError.cancelled
    }
}

/// 一个带着「用户内容」的错误：面包屑和 `FailReason` 里只许出现它的类型名，不许出现里面的字。
private struct RDBoom: Error {
    let secret: String
}

private struct RDThrowingTransport: AssistantTransport {
    func send(_ request: AssistantCloudRequest) async throws -> AssistantCloudResponse {
        throw RDBoom(secret: "Corner Bakery £4.50")
    }
}

/// 有三个金额的付款页：总额 4.50 在最后。
private let rdPage = "Corner Bakery\nFlat white\t£3.20\nCroissant\t£1.30\nTotal\t£4.50"
/// 一个金额都没有的页。
private let rdNoMoneyPage = "Thank you for visiting\nSee you soon"
private let rdShops = ["Coffee", "Food", "Grocery"]

/// 一份六格的回话正文（`AssistantJSON` 渲染，免得手拼转义）。
private func rdAnswer(amount: String, merchant: String = "Corner Bakery", currency: String = "GBP",
                      category: String = "Grocery", date: String = "none", cardName: String = "none") -> String {
    AssistantJSON.object(["merchant": .string(merchant), "amount": .string(amount), "currency": .string(currency),
                          "category": .string(category), "date": .string(date), "cardName": .string(cardName)]).rendered()
}

private func rdReply(_ json: String,
                     stop: AssistantCloudResponse.StopReason = .endTurn,
                     model: String? = "claude-haiku-5-5") -> ScriptedAssistantTransport.Step {
    .reply(AssistantCloudResponse(content: [["type": "text", "text": .string(json)]],
                                  stopReason: stop,
                                  usage: AssistantUsage(inputTokens: 700, outputTokens: 60),
                                  model: model))
}

private func rdReader(_ transport: any AssistantTransport,
                      permitted: @escaping @Sendable () async -> Bool = { true },
                      deadline: TimeInterval = 5,
                      scrub: (@Sendable (String) async -> ScreenshotTextScrubber.Outcome)? = nil) -> ScreenshotCloudReader {
    var reader = ScreenshotCloudReader(transport: transport, permitted: permitted, deadline: deadline)
    if let scrub { reader.scrub = scrub }
    return reader
}

// MARK: - 全部的 LedgerIntentError

/// 方案 §2.1 第 1 条：只认这三种。**不带 default 的穷举**：以后 `LedgerIntentError` 加了 case，这里编不过，逼着写的人来决定「要不要往外发」。
private func rdExpectedCover(_ error: LedgerIntentError) -> Bool {
    switch error {
    case .deviceNotSupported, .appleIntelligenceNotEnabled, .modelNotReady:
        return true
    case .emptyInput, .unreadableImage, .noTextRecognized, .onDeviceAIOffInRegion, .modelUnavailable,
         .invalidAmount, .invalidPeriod, .notAPaymentPage, .aiContextTooLong, .aiGuardrail,
         .modelAssetsMissing, .aiLanguageUnsupported, .aiFailed, .databaseUnavailable,
         .wholeLedgerNotConfirmed, .draftSessionExpired, .amountUnparseable, .amountIsZero:
        return false
    }
}

/// 每个 case 一个（带关联值的给一个值）。上面那个 switch 加 case 时，这个清单也要跟着补。
private let rdAllLedgerIntentErrors: [LedgerIntentError] = [
    .emptyInput, .unreadableImage, .noTextRecognized, .deviceNotSupported, .onDeviceAIOffInRegion,
    .appleIntelligenceNotEnabled, .modelNotReady, .modelUnavailable("reason unknown"),
    .invalidAmount, .invalidPeriod, .notAPaymentPage, .aiContextTooLong, .aiGuardrail,
    .modelAssetsMissing, .aiLanguageUnsupported, .aiFailed("reason unknown"),
    .databaseUnavailable, .wholeLedgerNotConfirmed, .draftSessionExpired,
    .amountUnparseable("abc"), .amountIsZero("0"),
]

// MARK: - 套件

@Suite("ScreenshotCloudReader：什么时候问、许不许、赛跑、悄悄退回")
struct ScreenshotCloudReaderTests {

    // MARK: ① covers

    @Test(arguments: rdAllLedgerIntentErrors)
    func coversMatchesTheExpectationForEveryError(_ error: LedgerIntentError) {
        #expect(ScreenshotCloudReader.covers(error) == rdExpectedCover(error))
    }

    @Test func coversIsExactlyTheThreeNotAvailableReasons() {
        let covered = rdAllLedgerIntentErrors.filter { ScreenshotCloudReader.covers($0) }
        #expect(covered.count == 3)
        #expect(ScreenshotCloudReader.covers(.deviceNotSupported))
        #expect(ScreenshotCloudReader.covers(.appleIntelligenceNotEnabled))
        #expect(ScreenshotCloudReader.covers(.modelNotReady))
        #expect(!ScreenshotCloudReader.covers(.onDeviceAIOffInRegion), "内地店面不往外发（215 只管三种）")
        #expect(!ScreenshotCloudReader.covers(.modelUnavailable("reason unknown")), "SDK 以后新加的原因，没见过的不往外发")
        #expect(!ScreenshotCloudReader.covers(.aiFailed("reason unknown")), "模型跑了出错的几种照旧退本机草稿")
    }

    // MARK: ② 许不许：顺序

    private func permission(consent: AssistantConsent, cardRev: Int, region: KeeperRegion = .us,
                            storefront: String? = "GBR",
                            entitledAfterRefresh: Bool, entitledBefore: Bool = false,
                            log: RDCallLog) async -> Bool {
        let gate = RDFlag()
        gate.set(entitledBefore)
        return await ScreenshotCloudReader.cloudPermission(
            consent: { log.add("consent"); return consent },
            cardRev: { log.add("cardRev"); return cardRev },
            consentRegion: { log.add("region"); return region },
            storefront: { log.add("storefront"); return storefront },
            refreshSubscription: { log.add("refresh"); gate.set(entitledAfterRefresh) },
            entitled: { log.add("entitled"); return gate.value })
    }

    /// 同意不是「同意」⇒ 停：订阅那头一次都不碰（连卡版本都不读）。
    @Test(arguments: [AssistantConsent.undecided, .declined])
    func withoutConsentNothingElseIsTouched(_ consent: AssistantConsent) async {
        let log = RDCallLog()
        let ok = await permission(consent: consent, cardRev: 2, entitledAfterRefresh: true, log: log)
        #expect(ok == false)
        #expect(log.count(of: "refresh") == 0, "没同意 ⇒ 订阅刷新一次都不碰")
        #expect(log.count(of: "entitled") == 0)
        #expect(log.count(of: "storefront") == 0, "没同意 ⇒ 店面也不读")
    }

    /// 同意了、但点过头的那张卡是旧卡（版本 < 2）⇒ 停：订阅那头一次都不碰。
    @Test(arguments: [0, 1])
    func anOldCardStopsBeforeTheSubscription(_ rev: Int) async {
        let log = RDCallLog()
        let ok = await permission(consent: .granted, cardRev: rev, entitledAfterRefresh: true, log: log)
        #expect(ok == false)
        #expect(log.count(of: "refresh") == 0, "旧卡 ⇒ 订阅刷新一次都不碰")
        #expect(log.count(of: "entitled") == 0)
        #expect(log.count(of: "storefront") == 0, "旧卡 ⇒ 店面也不读")
    }

    /// 同意了、卡版本也是 2，但同意的那一区不是美国（先在美国卡上点过「好」、后来又点了内地卡：库里是「同意 + 区 cn + 版本 2」）⇒ 停：订阅那头一次都不碰。
    @Test func aMainlandConsentStopsBeforeTheSubscriptionEvenOnTheNewCardRevision() async {
        let log = RDCallLog()
        let ok = await permission(consent: .granted, cardRev: 2, region: .cn, entitledAfterRefresh: true, log: log)
        #expect(ok == false, "区是 cn ⇒ 不许（内地不走这条路）")
        #expect(log.count(of: "refresh") == 0, "区不对 ⇒ 订阅刷新一次都不碰")
        #expect(log.count(of: "entitled") == 0)
        #expect(log.count(of: "storefront") == 0, "区不对 ⇒ 店面也不读")
    }

    /// 三道本地闸都过了、店面现读是内地 ⇒ 不许，订阅刷新一次都不碰（店面刚切到内地的第一次，存着的店面还是旧的，`onDeviceModelAllowed` 拦不住）。
    @Test func aMainlandStorefrontStopsBeforeTheSubscription() async {
        let log = RDCallLog()
        let ok = await permission(consent: .granted, cardRev: 2, region: .us, storefront: "CHN", entitledAfterRefresh: true, log: log)
        #expect(ok == false, "店面是内地 ⇒ 不许")
        #expect(log.count(of: "storefront") == 1, "现读一次")
        #expect(log.count(of: "refresh") == 0, "内地 ⇒ 订阅刷新一次都不碰")
        #expect(log.count(of: "entitled") == 0)
    }

    /// 别的店面（含香港、台湾：`isMainland` 只认恰好 "CHN"）⇒ 照旧走到订阅那一步。
    @Test(arguments: ["GBR", "USA", "HKG", "TWN"])
    func aNonMainlandStorefrontGoesOnToTheSubscription(_ code: String) async {
        let log = RDCallLog()
        let ok = await permission(consent: .granted, cardRev: 2, region: .us, storefront: code, entitledAfterRefresh: true, log: log)
        #expect(ok == true)
        #expect(log.count(of: "storefront") == 1)
        #expect(log.count(of: "refresh") == 1)
    }

    /// 读不到店面（nil）⇒ 照旧往下走（和 `onDeviceModelAllowed`「不知道店面 ⇒ 许」同一口径）；没订着照样是 false。
    @Test func anUnreadableStorefrontGoesOnLikeAnUnknownOne() async {
        let log = RDCallLog()
        let ok = await permission(consent: .granted, cardRev: 2, region: .us, storefront: nil, entitledAfterRefresh: true, log: log)
        #expect(ok == true)
        #expect(log.count(of: "storefront") == 1)
        #expect(log.count(of: "refresh") == 1)

        let logNotSubscribed = RDCallLog()
        let notSubscribed = await permission(consent: .granted, cardRev: 2, region: .us, storefront: nil,
                                             entitledAfterRefresh: false, log: logNotSubscribed)
        #expect(notSubscribed == false)
        #expect(logNotSubscribed.count(of: "refresh") == 1)
    }

    /// 区是美国：照旧（同意 + 版本 2 + 订着 ⇒ 许）。
    @Test func anAmericanConsentOnTheNewCardIsAllowedAsBefore() async {
        let log = RDCallLog()
        let ok = await permission(consent: .granted, cardRev: 2, region: .us, entitledAfterRefresh: true, log: log)
        #expect(ok == true)
        #expect(log.count(of: "refresh") == 1)
    }

    /// 同意 + 新卡，但没订：刷新一次、然后 false。
    @Test func grantedOnTheNewCardButNotSubscribedRefreshesOnceThenSaysNo() async {
        let log = RDCallLog()
        let ok = await permission(consent: .granted, cardRev: 2, entitledAfterRefresh: false, log: log)
        #expect(ok == false)
        #expect(log.count(of: "refresh") == 1)
    }

    /// 刷新之前闸是「没订」、刷新之后才是「订着」（后台冷启动）：结果必须是后者；而且顺序是 同意 → 卡版本 → 区 → 店面 → 刷新 → 订阅。
    @Test(arguments: [2, 3])
    func theSubscriptionIsReadAfterTheRefresh(_ rev: Int) async throws {
        let log = RDCallLog()
        let ok = await permission(consent: .granted, cardRev: rev, entitledAfterRefresh: true, entitledBefore: false, log: log)
        #expect(ok == true, "卡版本 ≥ 2 都行；订阅以刷新之后为准")

        #expect(log.all.first == "consent")
        let cardRev = try #require(log.firstIndex(of: "cardRev"))
        let region = try #require(log.firstIndex(of: "region"))
        let storefront = try #require(log.firstIndex(of: "storefront"))
        let refresh = try #require(log.firstIndex(of: "refresh"))
        let entitled = try #require(log.firstIndex(of: "entitled"))
        #expect(cardRev < refresh, "先看卡版本、再刷新订阅")
        #expect(region < refresh, "先看同意的那一区、再刷新订阅")
        #expect(region < storefront, "三道本地闸过了才读店面")
        #expect(storefront < refresh, "先读店面、再刷新订阅")
        #expect(refresh < entitled, "刷新完了才读订阅那一半")
    }

    // MARK: ③ read：不许 ⇒ 一个字节不发

    @Test func aReaderThatIsNotPermittedSendsNothing() async {
        let transport = ScriptedAssistantTransport([rdReply(rdAnswer(amount: "4.50"))])
        let attempt = await rdReader(transport, permitted: { false }).read(ocrText: rdPage, shops: rdShops)

        #expect(transport.requests.isEmpty, "不许 ⇒ send 一次都没调")
        #expect(attempt.status == .notSent)
        #expect(attempt.notSent == .notAllowed)
        #expect(attempt.prepared == nil, "没许就不抹信息")
        #expect(attempt.breadcrumb == "没许")
    }

    // MARK: ③ read：许了 ⇒ 请求体就是 request(...)

    @Test func aPermittedReadSendsExactlyTheApprovedRequestAndAcceptsAGoodAnswer() async throws {
        let prepared = await ScreenshotCloudReader.prepare(ocrText: rdPage, shops: rdShops)
        #expect(prepared.blocked == nil)
        #expect(prepared.amounts.contains("4.50"))
        #expect(prepared.shops == rdShops)

        let transport = ScriptedAssistantTransport([rdReply(rdAnswer(amount: "4.50", currency: "GBP", category: "grocery"))])
        let attempt = await rdReader(transport).read(ocrText: rdPage, shops: rdShops)

        let expected = ScreenshotCloudPrompt.request(amounts: prepared.amounts, shops: prepared.shops, text: prepared.text)
        #expect(transport.requests == [expected], "发出去的就是批准的那一份请求，一次")
        #expect(attempt.prepared == prepared)

        #expect(attempt.status == .accepted)
        #expect(attempt.void == nil)
        #expect(attempt.failure == nil)
        #expect(attempt.notSent == nil)
        let fields = try #require(attempt.fields)
        #expect(fields.amount == 4.5)
        #expect(fields.category == "Grocery", "名单里那一项的原文")
        #expect(attempt.raw?.amount == "4.50")
        #expect(attempt.model == "claude-haiku-5-5", "模型名从回话里取")
        #expect(attempt.stopReason == .endTurn)
        #expect(attempt.usage?.inputTokens == 700)
        #expect(attempt.usage?.outputTokens == 60)
        let latency = try #require(attempt.latencyMs)
        #expect(latency >= 0)
        #expect(attempt.breadcrumb == "读成功")
    }

    // MARK: ③ read：付款方式要在发出去的字里找得到

    /// `ask` 把发出去的那一段字（抹过、截过的 `Prepared.text`）交给 `ScreenshotCloudPrompt.read` 核付款方式：文字里有的留下，没有的 ⇒ `none`；
    /// 付款方式对不上不作废整份（其余格照用）；`raw` 仍是模型写的原样。
    @Test func theCardNameIsCheckedAgainstTheTextThatWasSent() async throws {
        let page = rdPage + "\nPaid with Visa Debit"
        let prepared = await ScreenshotCloudReader.prepare(ocrText: page, shops: rdShops)
        try #require(prepared.blocked == nil)
        #expect(prepared.text.contains("Visa Debit"), "前提：抹信息没碰这一行")

        let found = await rdReader(ScriptedAssistantTransport([rdReply(rdAnswer(amount: "4.50", cardName: "visa  debit"))]))
            .read(ocrText: page, shops: rdShops)
        #expect(found.status == .accepted)
        #expect(found.fields?.cardName == "visa debit", "文字里有（不分大小写、空白并成一个）⇒ 留下，写法是模型的")
        #expect(found.raw?.cardName == "visa  debit", "六格原样")

        let missing = await rdReader(ScriptedAssistantTransport([rdReply(rdAnswer(amount: "4.50", cardName: "Amex Platinum"))]))
            .read(ocrText: page, shops: rdShops)
        #expect(missing.status == .accepted, "付款方式对不上不作废整份")
        #expect(missing.fields?.amount == 4.5)
        #expect(missing.fields?.cardName == "none", "文字里没有 ⇒ 当没读到")
        #expect(missing.raw?.cardName == "Amex Platinum", "六格原样")
    }

    // MARK: ③ read：作废

    @Test func anAmountThatIsNotListedVoidsTheAnswer() async {
        let transport = ScriptedAssistantTransport([rdReply(rdAnswer(amount: "9.99"))])
        let attempt = await rdReader(transport).read(ocrText: rdPage, shops: rdShops)
        #expect(attempt.status == .void)
        #expect(attempt.void == .amountNotListed)
        #expect(attempt.fields == nil)
        #expect(attempt.raw?.amount == "9.99")
        #expect(attempt.breadcrumb == "作废（amount_not_listed）")
    }

    @Test func aNoneAmountVoidsTheAnswer() async {
        let transport = ScriptedAssistantTransport([rdReply(rdAnswer(amount: "none"))])
        let attempt = await rdReader(transport).read(ocrText: rdPage, shops: rdShops)
        #expect(attempt.status == .void)
        #expect(attempt.void == .amountNone)
        #expect(attempt.breadcrumb == "作废（amount_none）")
    }

    @Test func aRefusalVoidsTheAnswerAndKeepsTheStopReason() async {
        let transport = ScriptedAssistantTransport([rdReply("", stop: .refusal)])
        let attempt = await rdReader(transport).read(ocrText: rdPage, shops: rdShops)
        #expect(attempt.status == .void)
        #expect(attempt.void == .refusal)
        #expect(attempt.raw == nil)
        #expect(attempt.stopReason == .refusal)
        #expect(attempt.model == "claude-haiku-5-5")
        #expect(attempt.breadcrumb == "作废（refusal）")
    }

    @Test func aMaxTokensStopVoidsTheAnswer() async {
        let transport = ScriptedAssistantTransport([rdReply(#"{"merchant": "Corner"#, stop: .maxTokens)])
        let attempt = await rdReader(transport).read(ocrText: rdPage, shops: rdShops)
        #expect(attempt.status == .void)
        #expect(attempt.void == .maxTokens)
        #expect(attempt.stopReason == .maxTokens)
    }

    @Test func anAnswerThatIsNotJSONVoidsAsUnreadable() async {
        let transport = ScriptedAssistantTransport([rdReply("The total is 4.50.")])
        let attempt = await rdReader(transport).read(ocrText: rdPage, shops: rdShops)
        #expect(attempt.status == .void)
        #expect(attempt.void == .unreadable)
        #expect(attempt.breadcrumb == "作废（unreadable）")
    }

    // MARK: ③ read：这一次不发

    @Test func noAmountCandidatesMeansNothingIsSent() async {
        let transport = ScriptedAssistantTransport([rdReply(rdAnswer(amount: "4.50"))])
        let attempt = await rdReader(transport).read(ocrText: rdNoMoneyPage, shops: rdShops)

        #expect(transport.requests.isEmpty, "抹完一个金额候选都没有 ⇒ 不发")
        #expect(attempt.status == .notSent)
        #expect(attempt.notSent == .noAmounts)
        #expect(attempt.prepared?.blocked == .noAmounts)
        #expect(attempt.breadcrumb == "没发（no_amounts）")
    }

    @Test func realAmountsChangedByTheScrubMeansNothingIsSent() async {
        let transport = ScriptedAssistantTransport([rdReply(rdAnswer(amount: "4.50"))])
        let changed: @Sendable (String) async -> ScreenshotTextScrubber.Outcome = { text in
            ScreenshotTextScrubber.Outcome(text: text, counts: [:], labeledShortNumbers: 0,
                                           realAmountsChanged: true, omittedCharacters: nil, systemCheck: .passed)
        }
        let attempt = await rdReader(transport, scrub: changed).read(ocrText: rdPage, shops: rdShops)

        #expect(transport.requests.isEmpty, "抹完真金额变了 ⇒ 不发（宁可不发也不发错）")
        #expect(attempt.status == .notSent)
        #expect(attempt.notSent == .amountsChangedByScrub)
        #expect(attempt.breadcrumb == "没发（amounts_changed_by_scrub）")
    }

    /// 审查 P0-5：系统识别没通过哨兵 ⇒ 一个字节都不发，原因词是 `detector_unavailable`（面包屑「没发（detector_unavailable）」）。
    @Test func aSystemDetectorThatFailsTheSentinelMeansNothingIsSent() async {
        let transport = ScriptedAssistantTransport([rdReply(rdAnswer(amount: "4.50"))])
        let failing: @Sendable (String) async -> ScreenshotTextScrubber.Outcome = { text in
            await ScreenshotTextScrubber.scrub(text, detector: { _ in [] })
        }
        let attempt = await rdReader(transport, scrub: failing).read(ocrText: rdPage, shops: rdShops)

        #expect(transport.requests.isEmpty, "识别没通过哨兵 ⇒ 不发")
        #expect(attempt.status == .notSent)
        #expect(attempt.notSent == .detectorUnavailable)
        #expect(attempt.breadcrumb == "没发（detector_unavailable）")
    }

    /// 两条都成立时先说「金额变了」（那条比「没候选」更要紧）。
    @Test func amountsChangedWinsOverNoAmounts() async {
        let changed: @Sendable (String) async -> ScreenshotTextScrubber.Outcome = { text in
            ScreenshotTextScrubber.Outcome(text: text, counts: [:], labeledShortNumbers: 0,
                                           realAmountsChanged: true, omittedCharacters: nil, systemCheck: .passed)
        }
        let prepared = await ScreenshotCloudReader.prepare(ocrText: rdNoMoneyPage, shops: rdShops, scrub: changed)
        #expect(prepared.blocked == .amountsChangedByScrub)
    }

    // MARK: ③ read：传输抛错

    @Test func aTransportErrorBecomesAQuietFailureWithOnlyTheTypeName() async throws {
        let transport = ScriptedAssistantTransport([.fail(.offline)])
        let attempt = await rdReader(transport).read(ocrText: rdPage, shops: rdShops)
        #expect(attempt.status == .failed)
        #expect(attempt.failure == .transport("AssistantTransportError"))
        #expect(attempt.fields == nil)
        #expect(attempt.prepared != nil)
        #expect(attempt.breadcrumb == "出错（AssistantTransportError）")
        #expect(transport.requests.count == 1, "不重试")
    }

    /// 错误里带着用户的字时：`FailReason` 和面包屑里只许有类型名。
    @Test func theBreadcrumbNeverCarriesAnythingFromTheError() async throws {
        let attempt = await rdReader(RDThrowingTransport()).read(ocrText: rdPage, shops: rdShops)
        #expect(attempt.status == .failed)
        guard case .transport(let name)? = attempt.failure else {
            Issue.record("该是传输出错")
            return
        }
        #expect(name.contains("RDBoom"))
        let line = attempt.breadcrumb
        #expect(!line.contains("Corner"))
        #expect(!line.contains("4.50"))
        #expect(!line.contains("£"))
    }

    // MARK: ③ read：截止

    /// 传输永不返回、也不理会取消，截止 0.2 秒 ⇒ 2 秒内返回、`.failed(.timeout)`；抹信息已经跑完的话 `prepared` 带上。
    @Test func aTransportThatNeverReturnsIsGivenUpOnAtTheDeadline() async {
        let blocker = RDBlocker()
        defer { blocker.release() }
        let reader = rdReader(RDHangingTransport(blocker: blocker), deadline: 0.2)

        let clock = ContinuousClock()
        let start = clock.now
        let attempt = await reader.read(ocrText: rdPage, shops: rdShops)
        let elapsed = clock.now - start

        #expect(elapsed < .seconds(2), "截止一到就要往下走，不能等那个不理会取消的假实现")
        #expect(attempt.status == .failed)
        #expect(attempt.failure == .timeout)
        #expect(attempt.breadcrumb == "超时")
        #expect(attempt.fields == nil)
    }

    /// 「许不许」那一步本身卡住（订阅刷新不返回）也算在这 10 秒里；还没许就不会发。
    @Test func aPermissionCheckThatNeverReturnsIsGivenUpOnToo() async {
        let blocker = RDBlocker()
        defer { blocker.release() }
        let transport = ScriptedAssistantTransport([rdReply(rdAnswer(amount: "4.50"))])
        let reader = rdReader(transport, permitted: { await blocker.wait(); return true }, deadline: 0.2)

        let clock = ContinuousClock()
        let start = clock.now
        let attempt = await reader.read(ocrText: rdPage, shops: rdShops)
        let elapsed = clock.now - start

        #expect(elapsed < .seconds(2))
        #expect(attempt.status == .failed)
        #expect(attempt.failure == .timeout)
        #expect(attempt.prepared == nil)
        #expect(transport.requests.isEmpty, "还没许就不会发")
    }

    @Test func theDefaultDeadlineIsTenSeconds() {
        #expect(ScreenshotCloudReader.defaultDeadline == 10)
        #expect(ScreenshotCloudReader.live().deadline == ScreenshotCloudReader.defaultDeadline)
        #expect(ScreenshotCloudReader.requiredCardRev == 2)
    }

    // MARK: ⑤ 店名单

    /// 开着的店去掉「其他」、不含关掉的店；用户自己开的店照名字放进去。和刷卡定店（`WSWalletShopPickerTests.cloudShops`）同一份口径。
    @Test @MainActor func theShopListIsTheOpenShopsWithoutOther() throws {
        let schema = Schema(versionedSchema: StreetSchemaV1.self)
        let container = try ModelContainer(for: schema,
                                           configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        let ctx = ModelContext(container)
        try TransactionManager.seedDefaultCategoriesIfEmpty(context: ctx)
        ctx.insert(TransactionCategory(name: "Climbing", sortOrder: 10, isUserCreated: true))
        ctx.insert(TransactionCategory(name: "Pottery", sortOrder: 11, isClosed: true, closedAt: Date(), isUserCreated: true))
        try ctx.save()

        let names = ScreenshotCloudReader.shopNames(context: ctx)
        #expect(names == ["Coffee", "Food", "Grocery", "Travel", "Shopping", "Fun", "Home", "Subs", "Climbing"])
        #expect(!names.contains("Other"))
        #expect(!names.contains("Pottery"))
    }
}
