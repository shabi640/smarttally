//
//  ScreenshotTextScrubberLimitTests.swift
//  financeTests · v7 · 截图记账抹信息补洞（审查 P2 第 3 条）：超长或恶意的文字别多耗电
//
//  审查：抹之前不限长度；`narrowStreetPatterns` 第二条（`ul.` / `al.`）在很长一串空格上是平方级；`isSameLineAddress` 每遇到一个分隔符就重建左右两半（O(分隔符数 × 行长)）。
//  做法：
//   · `prepare`：抹之前先看原文长度（UTF-16 单元），超过上限（30,000）⇒ 这一次不发（`.textTooLong`），连抹都不抹（`Prepared.text` 是空串、金额候选空）；
//   · 另一道比总长更紧的估算（`ScreenshotTextScrubber.scrubWork`：每行的数字块数 × 行长，加起来）超过上限也一样不发：
//     `DraftAudit.moneyMentions`（不是这一批能改的文件）对「一行里很多个整数」是平方级的，几万字以内的恶意输入照样要跑几十秒；
//   · 两处平方级在抹信息自己的文件里修掉：`ul.` / `al.` 规则像别的街道规则一样只看 ≤ 70 字的块；同一行「街道, 邮编 城市」先卡总长再切。
//  商家、人名、地址一律编的。
//

import Testing
import Foundation
@testable import finance

private typealias Scrub = ScreenshotTextScrubber

private let shops = ["Coffee", "Food", "Grocery"]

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

/// 数调用次数、直接交回一份「哨兵通过」的 Outcome（不跑真抹法，省时间）。
private func countingScrub(_ counter: Counter) -> @Sendable (String) async -> Scrub.Outcome {
    return { (text: String) async -> Scrub.Outcome in
        counter.bump()
        return Scrub.Outcome(text: text, counts: [:], labeledShortNumbers: 0, realAmountsChanged: false,
                             omittedCharacters: nil, systemCheck: .passed)
    }
}

private func seconds(since start: ContinuousClock.Instant) -> Double {
    let d = start.duration(to: ContinuousClock().now)
    return Double(d.components.seconds) + Double(d.components.attoseconds) / 1e18
}

@Suite("ScreenshotTextScrubber：长度封顶和平方级（审查 P2-3）", .serialized)
struct ScreenshotTextScrubberLimitTests {

    // MARK: 总长封顶

    @Test func theLimitIsThirtyThousandUTF16Units() {
        #expect(Scrub.maxInputUnits == 30_000)
        #expect(ScreenshotCloudReader.NotSentReason.textTooLong.rawValue == "text_too_long")
    }

    @Test func aTextOverTheLimitIsNeitherScrubbedNorSent() async {
        let counter = Counter()
        let text = String(repeating: "a", count: 30_001) + "\nTotal\t£4.50"
        let prepared = await ScreenshotCloudReader.prepare(ocrText: text, shops: shops, scrub: countingScrub(counter))
        #expect(prepared.blocked == .textTooLong)
        #expect(counter.value == 0, "连抹都不抹")
        #expect(prepared.text == "")
        #expect(prepared.amounts.isEmpty)
        #expect(prepared.shops == shops)
        #expect(prepared.scrub.text == "")
    }

    @Test func aTextExactlyAtTheLimitIsNotBlockedForLength() async {
        let counter = Counter()
        let text = String(repeating: "a", count: 29_988) + "\nTotal\t£4.50"          // 29,988 + 12 = 30,000 个 UTF-16 单元
        #expect(text.utf16.count == Scrub.maxInputUnits)
        let prepared = await ScreenshotCloudReader.prepare(ocrText: text, shops: shops, scrub: countingScrub(counter))
        #expect(prepared.blocked == nil)
        #expect(counter.value == 1)
        #expect(prepared.amounts.contains("4.50"))
    }

    @Test func theLengthIsCountedInUTF16UnitsNotCharacters() async {
        let counter = Counter()
        // 每个「😀」是 1 个 Character、2 个 UTF-16 单元：15,001 个 = 30,002 个单元
        let over = String(repeating: "😀", count: 15_001)
        #expect(over.count == 15_001)
        let blocked = await ScreenshotCloudReader.prepare(ocrText: over, shops: shops, scrub: countingScrub(counter))
        #expect(blocked.blocked == .textTooLong)
        #expect(counter.value == 0)

        let atLimit = String(repeating: "😀", count: 15_000)
        let notBlocked = await ScreenshotCloudReader.prepare(ocrText: atLimit, shops: shops, scrub: countingScrub(counter))
        #expect(notBlocked.blocked != .textTooLong)
        #expect(counter.value == 1)
    }

    @Test func tooLongComesBeforeEverythingElse() async {
        // 识别没通过、金额变了、没候选，都排在「太长」后面
        let failing: @Sendable (String) async -> Scrub.Outcome = { (text: String) async -> Scrub.Outcome in
            Scrub.Outcome(text: text, counts: [:], labeledShortNumbers: 0, realAmountsChanged: true,
                          omittedCharacters: nil, systemCheck: .failed)
        }
        let prepared = await ScreenshotCloudReader.prepare(ocrText: String(repeating: "a", count: 40_000), shops: shops, scrub: failing)
        #expect(prepared.blocked == .textTooLong)
    }

    @Test func aReaderSendsNothingForATextOverTheLimit() async {
        let transport = ScriptedAssistantTransport([])
        let reader = ScreenshotCloudReader(transport: transport, permitted: { true }, deadline: 5)
        let attempt = await reader.read(ocrText: String(repeating: "Total\t£4.50\n", count: 6_000), shops: shops)
        #expect(transport.requests.isEmpty, "太长 ⇒ 一个字节都不发")
        #expect(attempt.status == .notSent)
        #expect(attempt.notSent == .textTooLong)
        #expect(attempt.breadcrumb == "没发（text_too_long）")
        #expect(attempt.prepared?.text == "")
    }

    // MARK: 比总长更紧的估算：一行里很多个整数（`DraftAudit.moneyMentions` 对它是平方级）

    @Test func aLongLineOfManySeparateIntegersIsNotSent() async {
        let counter = Counter()
        let line = String(repeating: "1 ", count: 1_500)                                  // 3,000 个单元、1,500 个数字块
        let prepared = await ScreenshotCloudReader.prepare(ocrText: "Total\t£4.50\n" + line, shops: shops, scrub: countingScrub(counter))
        #expect(prepared.blocked == .textTooLong)
        #expect(counter.value == 0)
        #expect(Scrub.scrubWork(of: "Total\t£4.50\n" + line) > Scrub.maxScrubWork)
    }

    @Test func anOrdinaryLongPageIsWellUnderTheWorkLimit() async {
        // 300 行、每行约 50 个字、七八个数字块的订单页：总长 1.5 万字上下，估算远低于上限（dev 里最重的一题是 78,463）
        var lines: [String] = []
        for i in 0..<300 {
            lines.append("Item \(1000 + i) Beispiel Artikel \(i % 7 + 1) Stk 2026 12 \(i)\t£\(i % 50).\(10 + i % 80)")
        }
        let page = lines.joined(separator: "\n") + "\nTotal\t£99.50"
        #expect(page.utf16.count < Scrub.maxInputUnits)
        #expect(Scrub.scrubWork(of: page) < Scrub.maxScrubWork / 2)
        let counter = Counter()
        let prepared = await ScreenshotCloudReader.prepare(ocrText: page, shops: shops, scrub: countingScrub(counter))
        #expect(prepared.blocked == nil)
        #expect(counter.value == 1)
    }

    @Test func theWorkEstimateIsDigitRunsTimesLineLengthSummedOverLines() {
        // 两行：「1 2 3」= 3 块 × 5 个单元；「ab 12」= 1 块 × 5 个单元
        #expect(Scrub.scrubWork(of: "1 2 3\nab 12") == 3 * 5 + 1 * 5)
        #expect(Scrub.scrubWork(of: "") == 0)
        // 全角数字先转半角再数（`foldFullWidth`）
        #expect(Scrub.scrubWork(of: "１ ２ ３") == 3 * 5)
    }

    // MARK: 复核 P2-A：一行里很多个「和金额重叠就不抹」的段（耗时 ∝ 段数 × 数字块数 × 行长，估算拦不住）

    /// 复核给的输入：`£1 ` + 150 个 `Tel 4960732 `（1,803 个单元，估算约 27 万、低于上限）。以前每段试换都要把整行的 `moneyMentions` 重算两遍（外推 100 秒以上）。
    @Test func aLineWithManyOverlapSensitiveSegmentsIsHandledQuickly() async {
        let text = "£1 " + String(repeating: "Tel 4960732 ", count: 150)
        #expect(Scrub.scrubWork(of: text) < Scrub.maxScrubWork, "估算拦不住这一条（复核说的）")
        let started = ContinuousClock().now
        // 外面再套一道 12 秒的保险：慢的话这一条只红、不挂死整套测试
        let prepared = await WalletShopRace.run(seconds: 12) { () -> ScreenshotCloudReader.Prepared in
            await ScreenshotCloudReader.prepare(ocrText: text, shops: shops)
        }
        let elapsed = seconds(since: started)
        #expect(prepared != nil, "12 秒还没回")
        #expect(elapsed < 2, "`prepare` 要在 2 秒内回（不发或照发都行）")
    }

    @Test func moreThanTwentySegmentsOnALineAreErasedWithoutATrialAndTheBackstopCatchesALostAmount() {
        // 每一段 `4960732` 后面紧挨币种代码 GBP ⇒ 是真金额。段数超过上限 ⇒ 这一行不再逐段试，段全抹，「要求二」发现真金额丢了
        let over = String(repeating: "Tel 4960732 GBP ", count: 21)
        let out = Scrub.scrub(over, systemSpans: [])
        #expect(out.counts[.phone] == 21, "21 段全抹")
        #expect(out.realAmountsChanged, "真金额被带走 ⇒ 这一次不发")
    }

    @Test func twentySegmentsOnALineAreStillTriedOneByOne() {
        let atLimit = String(repeating: "Tel 4960732 GBP ", count: 20)
        let out = Scrub.scrub(atLimit, systemSpans: [])
        #expect(out.counts[.phone] == 0, "逐段试：每一段抹了都会带走真金额，所以都放过")
        #expect(!out.realAmountsChanged)
        #expect(out.text == atLimit.trimmingCharacters(in: .whitespaces) || out.text == atLimit)
    }

    @Test func manySegmentsOnALineWithoutAnyAmountAreErasedAndNothingIsLost() {
        let line = String(repeating: "Tel 4960732 ", count: 30)
        let out = Scrub.scrub(line + "\nTotal\t£4.50", systemSpans: [])
        #expect(out.counts[.phone] == 30)
        #expect(!out.realAmountsChanged)
        #expect(out.text.hasSuffix("Total\t£4.50"))
    }

    // MARK: 复核 P2-H：逐行 / 逐段现编正则（行为不变，只看用时）

    /// `emailSpans` 每行、`printedDatesInside` 每段、`longRunPieces` 每串、`isFourDigitYearDate` 每块都现编正则：几万字、上万行的输入就是上万次编译。
    /// 改前实测（同步核心，3 万个单元）：`@⏎` × 15,000 行 5.4 秒；`a@b⏎` × 7,500 行 2.7 秒。
    /// （`Tel 06-12-20-25-33⏎` × 1,500 行 改前 1.31 秒、改后 1.31 秒没变：那里的用时是每行 5 次 `DraftAudit.printedDates` / `moneyMentions` 调用，不是现编正则，
    /// DraftAudit 不是这一批能改的文件；逐段试换的总活有 `maxTrialWork` 封顶，最坏约 1.5 秒。）
    @Test func regexesAreCompiledOnceNotPerLineOrPerSegment() {
        let shapes: [(String, String)] = [
            ("@⏎", String(repeating: "@\n", count: 15_000)),
            ("a@b⏎", String(repeating: "a@b\n", count: 7_500)),
        ]
        for (name, text) in shapes {
            let started = ContinuousClock().now
            _ = Scrub.scrub(text, systemSpans: [])
            #expect(seconds(since: started) < 0.8, "\(name) 的 3 万个单元要在 0.8 秒内抹完")
        }
    }

    // MARK: 两处平方级

    /// `ul.` / `al.` 规则：`ul. A` + 很长一串空格 + 不是数字的结尾，以前是平方级（5 万个空格实测 41 秒）。
    @Test func theUlRuleIsLinearOnALongRunOfSpaces() {
        let text = "ul. A" + String(repeating: " ", count: 49_990) + "x"
        let started = ContinuousClock().now
        let out = Scrub.scrub(text, systemSpans: [])
        let elapsed = seconds(since: started)
        #expect(out.counts[.address] == 0, "不是街道行：一处都没抹")
        #expect(elapsed < 2, "5 万字一行空格也要在 2 秒内抹完")
    }

    @Test func theNarrowStreetRulesOnlyLookAtBlocksOfSeventyUnitsOrLess() {
        // 正常的波兰街道行照抹
        #expect(Scrub.scrub("ul. Kwiatowa 12/3", systemSpans: []).text == "[address]")
        #expect(Scrub.scrub("Zamówienie\tal. Jerozolimskie 44", systemSpans: []).text == "Zamówienie\t[address]")
        // 71 个单元以上的块不是街道行
        let long = "ul. " + String(repeating: "Kwiatowa ", count: 8) + "12"
        #expect(long.utf16.count > 70)
        #expect(Scrub.scrub(long, systemSpans: []).text == long)
    }

    /// 同一行「街道, 邮编 城市」：分隔符很多的超长行以前是 O(分隔符数 × 行长)（5 万个间隔号实测 3.9 秒）。
    @Test func theSameLineAddressRuleIsLinearOnALongLineOfSeparators() {
        for separator in ["·", ",", "; ", " - ", "| "] {
            let text = String(repeating: separator, count: 50_000 / separator.utf16.count)
            let started = ContinuousClock().now
            let out = Scrub.scrub(text, systemSpans: [])
            let elapsed = seconds(since: started)
            #expect(out.counts[.address] == 0, "全是分隔符：一处都没抹")
            #expect(elapsed < 2, "分隔符 \(separator) 的 5 万字一行要在 2 秒内抹完")
        }
    }

    @Test func aNormalSameLineAddressIsStillScrubbed() {
        #expect(Scrub.scrub("Musterstraße 12, 10115 Berlin", systemSpans: []).text == "[address]")
        #expect(Scrub.scrub("Hoofdstraat 12 · 1234 AB Utrecht", systemSpans: []).text == "[address]")
        #expect(Scrub.scrub("Rue de Rivoli 12, 75001 Paris, France", systemSpans: []).text == "[address]")
    }
}
