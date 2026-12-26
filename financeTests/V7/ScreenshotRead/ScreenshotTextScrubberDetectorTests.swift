//
//  ScreenshotTextScrubberDetectorTests.swift
//  financeTests · v7 · 截图记账抹信息补洞（审查 P0-5）：系统识别出了问题，这一次就别发
//
//  审查：`scrub` 没有任何「系统识别真的跑了」的检查（SDK 的 `dataDetectorMatches` 不会抛错，出了任何问题对代码来说都等于「一个都没找到」）。
//  没有标签的本地电话（`Call us on 0113 496 0123`）、没有标签的英美地址只能靠系统识别兜；系统识别一个都没返回时，它们原样发出去。
//  总控的决定（认不准就不发）：异步入口 `scrub(_:detector:…)` 的识别入口可以换掉；发之前先让同一个入口认一句内置的已知文字（哨兵：一个地址 + 本地电话 + `+44` 电话），
//  电话和地址都认出来才算通过；认不出、或超过时限没回 ⇒ `Outcome.systemCheck == .failed`，`prepare` 只在 `.passed` 时才可能发，否则 `blocked = .detectorUnavailable`。
//  通过的结果在进程里记 5 分钟（只记通过；缓存只给生产那一个识别入口用，假识别各用各的一份）。
//  同时补纯规则：`anna@example. com`（点后多一个空格）。
//
//  假识别都是手写的闭包；「生产识别入口在模拟器里实跑哨兵」那几条依赖模拟器上系统的数据识别。示例文字、号码都是编的（`0113 496 0xxx` 是 Ofcom 留给影视的号段）。
//

import Testing
import Foundation
@testable import finance

private typealias Scrub = ScreenshotTextScrubber

private let shops = ["Coffee", "Food", "Grocery"]
private let phonePage = "Call us on 0113 496 0123\nTotal £4.50"

// MARK: - 小工具

private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var n = 0

    func bump() {
        lock.lock()
        n += 1
        lock.unlock()
    }

    var value: Int {
        lock.lock()
        defer { lock.unlock() }
        return n
    }
}

/// 「永不返回、也不理会取消」：`wait()` 一直挂着，直到测试结尾 `release()`。
private final class Blocker: @unchecked Sendable {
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

/// 一只可以拨快的钟（测缓存过期）。
private final class FakeClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current = ContinuousClock().now

    var now: ContinuousClock.Instant {
        lock.lock()
        defer { lock.unlock() }
        return current
    }

    func advance(seconds: Int) {
        lock.lock()
        current = current.advanced(by: .seconds(seconds))
        lock.unlock()
    }
}

/// 什么都不返回。
private let findsNothing: Scrub.SystemDetector = { (_: String) async -> [Scrub.Hit] in [] }

/// 只认电话：任何文字都回一个电话命中。
private let findsOnlyAPhone: Scrub.SystemDetector = { (_: String) async -> [Scrub.Hit] in
    [Scrub.Hit(start: 0, end: 4, kind: .phone, always: false)]
}

/// 只认地址。
private let findsOnlyAnAddress: Scrub.SystemDetector = { (_: String) async -> [Scrub.Hit] in
    [Scrub.Hit(start: 0, end: 4, kind: .address, always: true)]
}

/// 认得哨兵那一句（电话 + 地址都回），别的文字什么都不回；每被调用一次数一次。
private func recognisesTheSentinel(_ counter: Counter) -> Scrub.SystemDetector {
    return { (text: String) async -> [Scrub.Hit] in
        counter.bump()
        guard text == Scrub.sentinelText else { return [] }
        let ns = text as NSString
        let phone = ns.range(of: "0113 496 0123")
        let address = ns.range(of: "Flat 3, 18 Birchwood Avenue\nHexley HX4 2QT")
        return [
            Scrub.Hit(start: address.location, end: address.location + address.length, kind: .address, always: true),
            Scrub.Hit(start: phone.location, end: phone.location + phone.length, kind: .phone, always: false),
        ]
    }
}

/// 一个什么都认不出的识别，数调用次数。
private func recognisesNothing(_ counter: Counter) -> Scrub.SystemDetector {
    return { (_: String) async -> [Scrub.Hit] in
        counter.bump()
        return []
    }
}

private func scrubbed(_ text: String) -> Scrub.Outcome {
    Scrub.scrub(text, systemSpans: [])
}

@Suite("ScreenshotTextScrubber：系统识别的哨兵（审查 P0-5）")
struct ScreenshotTextScrubberDetectorTests {

    // MARK: 识别出了问题 ⇒ 这一次不发

    @Test func aDetectorThatReturnsNothingMeansNothingIsSent() async {
        let prepared = await ScreenshotCloudReader.prepare(ocrText: phonePage, shops: shops, scrub: { (text: String) async -> Scrub.Outcome in
            await Scrub.scrub(text, detector: findsNothing)
        })
        #expect(prepared.blocked == .detectorUnavailable)
        #expect(prepared.scrub.systemCheck == .failed)
        #expect(ScreenshotCloudReader.NotSentReason.detectorUnavailable.rawValue == "detector_unavailable")
    }

    @Test func aDetectorThatNeverAnswersMeansNothingIsSentAndTheTestEndsNearTheDeadline() async {
        let blocker = Blocker()
        let hanging: Scrub.SystemDetector = { (_: String) async -> [Scrub.Hit] in
            await blocker.wait()
            return []
        }
        let clock = ContinuousClock()
        let started = clock.now
        // 外面再套一道 5 秒的保险：哨兵没有时限的话，这一条不会挂死整套测试
        let outcome = await WalletShopRace.run(seconds: 5) { () -> Scrub.Outcome in
            await Scrub.scrub(phonePage, detector: hanging, sentinelDeadline: 0.3)
        }
        let elapsed = started.duration(to: clock.now)
        blocker.release()

        #expect(outcome != nil, "哨兵要有自己的时限，不能挂到外面的保险才放行")
        #expect(outcome?.systemCheck == .failed)
        #expect(elapsed < .seconds(2), "时限 0.3 秒，测试在时限附近就结束")

        let prepared = await ScreenshotCloudReader.prepare(ocrText: phonePage, shops: shops, scrub: { (_: String) async -> Scrub.Outcome in
            outcome ?? Scrub.scrub(phonePage, systemSpans: [])
        })
        #expect(prepared.blocked == .detectorUnavailable)
    }

    @Test func aDetectorThatOnlyFindsPhonesIsNotEnough() async {
        let out = await Scrub.scrub(phonePage, detector: findsOnlyAPhone)
        #expect(out.systemCheck == .failed)
        let prepared = await ScreenshotCloudReader.prepare(ocrText: phonePage, shops: shops, scrub: { (text: String) async -> Scrub.Outcome in
            await Scrub.scrub(text, detector: findsOnlyAPhone)
        })
        #expect(prepared.blocked == .detectorUnavailable)
    }

    @Test func aDetectorThatOnlyFindsAddressesIsNotEnough() async {
        let out = await Scrub.scrub(phonePage, detector: findsOnlyAnAddress)
        #expect(out.systemCheck == .failed)
    }

    @Test func aDetectorThatRecognisesTheSentinelPasses() async {
        let counter = Counter()
        let prepared = await ScreenshotCloudReader.prepare(ocrText: phonePage, shops: shops, scrub: { (text: String) async -> Scrub.Outcome in
            await Scrub.scrub(text, detector: recognisesTheSentinel(counter))
        })
        #expect(prepared.scrub.systemCheck == .passed)
        #expect(prepared.blocked == nil)
        #expect(prepared.amounts.contains("4.50"))
    }

    // MARK: 顺序：识别没通过先于「金额变了」「没候选」；没走哨兵的一律不发

    @Test func aFailedDetectorComesBeforeAmountsChangedAndNoAmounts() async {
        let noMoney = await ScreenshotCloudReader.prepare(ocrText: "Thank you for visiting", shops: shops, scrub: { (text: String) async -> Scrub.Outcome in
            await Scrub.scrub(text, detector: findsNothing)
        })
        #expect(noMoney.blocked == .detectorUnavailable, "没候选也说识别的事")

        let changedButUnchecked: @Sendable (String) async -> Scrub.Outcome = { (text: String) async -> Scrub.Outcome in
            Scrub.Outcome(text: text, counts: [:], labeledShortNumbers: 0, realAmountsChanged: true,
                          omittedCharacters: nil, systemCheck: .failed)
        }
        let changed = await ScreenshotCloudReader.prepare(ocrText: phonePage, shops: shops, scrub: changedButUnchecked)
        #expect(changed.blocked == .detectorUnavailable, "金额变了也先说识别的事")
    }

    @Test func anOutcomeThatNeverWentThroughTheSentinelIsNeverSent() async {
        // 同步核心不查哨兵 = `.notChecked`；手拼的 Outcome 也一样
        #expect(scrubbed(phonePage).systemCheck == .notChecked)
        let handBuilt: @Sendable (String) async -> Scrub.Outcome = { (text: String) async -> Scrub.Outcome in
            Scrub.Outcome(text: text, counts: [:], labeledShortNumbers: 0, realAmountsChanged: false,
                          omittedCharacters: nil, systemCheck: .notChecked)
        }
        let prepared = await ScreenshotCloudReader.prepare(ocrText: phonePage, shops: shops, scrub: handBuilt)
        #expect(prepared.blocked == .detectorUnavailable)
        #expect(prepared.amounts.contains("4.50"), "有候选，只是没走哨兵")
    }

    // MARK: 缓存：通过的记 5 分钟，没通过的不记，假识别吃不到生产那一份

    @Test func aPassIsRememberedAndTheSecondCallSkipsTheSentinel() async {
        let counter = Counter()
        let cache = Scrub.SentinelCache()
        let detector = recognisesTheSentinel(counter)

        let first = await Scrub.scrub(phonePage, detector: detector, sentinelCache: cache)
        #expect(first.systemCheck == .passed)
        #expect(counter.value == 2, "第一次：哨兵 + 真文字")

        let second = await Scrub.scrub(phonePage, detector: detector, sentinelCache: cache)
        #expect(second.systemCheck == .passed)
        #expect(counter.value == 3, "第二次吃缓存：只剩真文字那一次")
    }

    @Test func aFailureIsNotRememberedSoTheNextCallChecksAgain() async {
        let counter = Counter()
        let cache = Scrub.SentinelCache()
        let detector = recognisesNothing(counter)

        let first = await Scrub.scrub(phonePage, detector: detector, sentinelCache: cache)
        #expect(first.systemCheck == .failed)
        #expect(!cache.isFresh)
        let afterFirst = counter.value

        let second = await Scrub.scrub(phonePage, detector: detector, sentinelCache: cache)
        #expect(second.systemCheck == .failed)
        #expect(counter.value == afterFirst * 2, "没通过不记：第二次又查了一遍哨兵")
    }

    @Test func theRememberedPassExpiresAfterFiveMinutes() async {
        let counter = Counter()
        let clock = FakeClock()
        let cache = Scrub.SentinelCache(now: { clock.now })
        let detector = recognisesTheSentinel(counter)

        _ = await Scrub.scrub(phonePage, detector: detector, sentinelCache: cache)
        let afterFirst = counter.value
        #expect(afterFirst == 2)

        clock.advance(seconds: 299)
        #expect(cache.isFresh)
        _ = await Scrub.scrub(phonePage, detector: detector, sentinelCache: cache)
        #expect(counter.value == afterFirst + 1, "299 秒：还在缓存里")

        clock.advance(seconds: 2)       // 过了第一次通过之后的 301 秒
        #expect(!cache.isFresh)
        _ = await Scrub.scrub(phonePage, detector: detector, sentinelCache: cache)
        #expect(counter.value == afterFirst + 1 + 2, "301 秒：缓存过期，哨兵重新查了一次")
    }

    @Test func aFakeDetectorWithoutItsOwnCacheNeverTouchesTheProductionOne() async {
        let counter = Counter()
        let detector = recognisesTheSentinel(counter)
        _ = await Scrub.scrub(phonePage, detector: detector)
        #expect(counter.value == 2, "生产那份缓存就算正好有效，假识别也照样先查哨兵")
        _ = await Scrub.scrub(phonePage, detector: detector)
        #expect(counter.value == 4, "没传缓存的假识别每一次都查哨兵")
    }

    // MARK: 生产识别入口（模拟器上系统的数据识别）

    @Test func theProductionDetectorRecognisesTheSentinelSentence() async {
        let hits = await Scrub.systemSpans(in: Scrub.sentinelText)
        #expect(Scrub.sentinelPasses(hits), "哨兵那句话本机真认得：电话和地址都要有命中")
        #expect(hits.contains { (hit: Scrub.Hit) -> Bool in hit.kind == .phone })
        #expect(hits.contains { (hit: Scrub.Hit) -> Bool in hit.kind == .address })
    }

    @Test func theProductionEntryPassesTheSentinelAndMayBeSent() async {
        let out = await Scrub.scrub(phonePage, sentinelCache: Scrub.SentinelCache())
        #expect(out.systemCheck == .passed)
        #expect(!out.text.contains("496 0123"), "系统识别兜住了没有标签的本地电话")

        // 全默认（生产缓存）
        let prepared = await ScreenshotCloudReader.prepare(ocrText: phonePage, shops: shops)
        #expect(prepared.scrub.systemCheck == .passed)
        #expect(prepared.blocked == nil)
        #expect(prepared.amounts.contains("4.50"))
    }

    // MARK: 纯规则：识字在邮箱最后那个点后面多读出一个空格

    @Test func anEmailWithASpaceAfterTheLastDotIsScrubbed() {
        let plain = scrubbed("anna@example. com")
        #expect(plain.text == "[email]")
        #expect(plain.counts[.email] == 1)

        let inLine = scrubbed("Mail anna@example. com today\nTotal\t£4.50")
        #expect(inLine.text == "Mail [email] today\nTotal\t£4.50")
        #expect(!inLine.realAmountsChanged)

        let dotted = scrubbed("anna.k@mail.example. co.uk")
        #expect(dotted.text.hasPrefix("[email]"))
    }

    @Test func theSpaceAfterTheDotNeverEatsAWordThatStartsWithACapital() {
        #expect(scrubbed("Write to info@shop. Thanks").text == "Write to info@shop. Thanks")
        #expect(scrubbed("info@shop.com. Thanks").text == "[email]. Thanks")
        #expect(scrubbed("anna@example. COM").text == "anna@example. COM", "只认小写字母")
        // 25 个小写字母：超过 24 个 = 一个词，不是域名后缀
        let longWord = String(repeating: "a", count: 25)
        #expect(scrubbed("anna@example. \(longWord)").text == "anna@example. \(longWord)")
    }

    @Test func thePriceLikeAtSignLinesAreStillLeftAlone() {
        #expect(scrubbed("3 @ 1.50").text == "3 @ 1.50")
        #expect(scrubbed("Qty 3 @ £1.50 each").text == "Qty 3 @ £1.50 each")
    }
}
