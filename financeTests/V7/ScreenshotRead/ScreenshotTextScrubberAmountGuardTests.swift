//
//  ScreenshotTextScrubberAmountGuardTests.swift
//  financeTests · v7 · 抹信息 × 金额：号码压过金额、真金额不许被悄悄抹掉（方案 §2.3a 第 1 条的两个要求和三处收窄）
//
//  ① 要求一：国际银行账号 / 付款账号 / 12 位以上的数字一律抹，哪怕 `DraftAudit.moneyMentions` 把里面几段当成了金额；
//     「和金额 / 日期重叠就不抹」只对电话这类短号码的命中有效，而且只在重叠的那个金额自己带小数、或紧挨币种、或左边有总额字样时才算。
//  ② 要求二：比的是抹前抹后 `moneyMentions` 的**全量**；只许「落在被抹掉那一段里的、不是真金额的」那些变，别的变化 ⇒ `realAmountsChanged`。
//  ③ 中文地址「X 单元」的「元」被当币种记号；总额字样、诱饵字样是「包含就算」（`Réservation` 里的 VAT、`Summerfield` 里的 SUMME）。
//
//  系统的 DataDetection 在模拟器里认不认得某种电话 / 地址，这一阶段没法跑来看：
//   · 逻辑类的单测直接给 `scrub(_:systemSpans:)` 塞**假的系统命中**（`Hit`），不依赖系统，Mac 上是确定的；
//   · 文件最后一段「系统识别」是真调 `await scrub(_:)` 的，写成「这一类该抹」的断言——机器归我们之后跑出来不对再调
//     （先看是不是系统没认这一种写法，别先怀疑逻辑）。
//  编的电话 / 地址 / 号码，商家一律品类名或编号。
//

import Testing
import Foundation
@testable import finance

private typealias Scrub = ScreenshotTextScrubber

private func scrubbed(_ text: String, system: [Scrub.Hit] = []) -> Scrub.Outcome {
    Scrub.scrub(text, systemSpans: system)
}

/// `needle` 在 `text` 里的位置做成一个假的系统命中。
private func fakeHit(_ text: String, _ needle: String, _ kind: Scrub.Kind, always: Bool) -> Scrub.Hit {
    let r = (text as NSString).range(of: needle)
    return Scrub.Hit(start: r.location, end: r.location + r.length, kind: kind, always: always)
}

@Suite("ScreenshotTextScrubber：号码压过金额、真金额不被抹")
struct ScreenshotTextScrubberAmountGuardTests {

    // MARK: 要求一：电话「和金额 / 日期重叠就不抹」，只在真金额时才算

    @Test func aPhoneHitOverARealDecimalAmountIsLeftAlone() {
        let text = "TOTAL\t12,50 EUR"
        let out = scrubbed(text, system: [fakeHit(text, "12,50", .phone, always: false)])
        #expect(out.text == text)
        #expect(out.counts[.phone] == 0)
        #expect(!out.realAmountsChanged, "没抹就没变")
    }

    @Test func aPhoneHitOverAPrintedDateIsLeftAlone() {
        let text = "Paid\t2025-03-09"
        let out = scrubbed(text, system: [fakeHit(text, "2025-03-09", .phone, always: false)])
        #expect(out.text == text)
        #expect(out.counts[.phone] == 0)
    }

    @Test func aPhoneHitOverAnIntegerRightNextToACurrencyCodeIsLeftAlone() {
        let text = "Amount GBP 250"
        let out = scrubbed(text, system: [fakeHit(text, "250", .phone, always: false)])
        #expect(out.text == text, "250 紧挨 GBP：是金额")
        #expect(out.counts[.phone] == 0)
    }

    @Test func aPhoneHitOverAnIntegerOnACurrencyCodeLineButAcrossATabIsScrubbed() {
        // 同一行有 GBP，所以 250 被当成金额候选放了进来；但中间隔着 TAB（识字块与块的分隔），不算「紧挨」，不带小数，左边没有总额字样：不是真金额。
        let text = "Amount GBP\t250"
        let out = scrubbed(text, system: [fakeHit(text, "250", .phone, always: false)])
        #expect(out.text == "Amount GBP\t[phone]")
        #expect(out.counts[.phone] == 1)
        #expect(!out.realAmountsChanged)
    }

    @Test func aPhoneHitOverAnIntegerRightOfATotalWordIsLeftAlone() {
        let text = "TOTAL\t2500"
        let out = scrubbed(text, system: [fakeHit(text, "2500", .phone, always: false)])
        #expect(out.text == text, "左边有总额字样：是金额（北欧 / 匈牙利的整数总额）")
    }

    // MARK: 要求一：总是抹的几类，哪怕里面有金额候选

    @Test func anAlwaysHitScrubsEvenIfItTakesAnIntegerCandidateAway() {
        let text = "Betrag EUR\tRef 4000 1234 5678"
        let out = scrubbed(text)
        #expect(out.text == "Betrag EUR\tRef [number]", "12 位的数字：号码压过金额")
        #expect(!out.realAmountsChanged)
    }

    @Test func aTwelveDigitRunOnATotalLineIsScrubbedButTheGuardTrips() {
        // 「拿不准就按变了算」：TOTAL 左边的整数是真金额的写法，它落在被抹掉的 12 位里——抹，但 realAmountsChanged = true，调用方这一次不发。
        let out = scrubbed("TOTAL\t1234 5678 9012")
        #expect(out.text == "TOTAL\t[number]")
        #expect(out.realAmountsChanged)
    }

    // MARK: 要求二：别的变化

    @Test func aRealAmountNextToAScrubbedNumberSurvivesAndNothingChanges() {
        let text = "Betrag EUR 12,50 Ref 4000 1234 5678 9012"
        let out = scrubbed(text)
        #expect(out.text == "Betrag EUR 12,50 Ref [number]")
        #expect(!out.realAmountsChanged)
        #expect(TransactionAIAnalyzer.amountChoices(in: out.text).contains("12.50"))
    }

    @Test func aHitThatDoesNotTouchAnyAmountLineNeverTripsTheGuard() {
        let text = "Billing\n12 Example Terrace\nKilbarrow\nTOTAL\t£10.00"
        let out = scrubbed(text, system: [fakeHit(text, "12 Example Terrace\nKilbarrow", .address, always: true)])
        #expect(out.text == "Billing\n[address]\n[address]\nTOTAL\t£10.00", "一行地址一个记号，行数不变")
        #expect(out.counts[.address] == 2)
        #expect(!out.realAmountsChanged)
        #expect(out.text.components(separatedBy: "\n").count == text.components(separatedBy: "\n").count)
    }

    @Test func anIntegerOutsideTheErasedRangeThatVanishesTripsTheGuard() {
        // 按位置判：被抹的只有「单元」两个字，它带着这一行唯一的币种记号（元）。抹完这一行不再是币种行，
        // 「2」和「28」两个整数一起掉出了候选——「2」在原文里的位置不在被抹区间里，「28」也不在：不能算「落在被抹掉的那一段里」。
        // （按「落在抹过的那一行里」判会放过它。）
        let text = "Block 2 单元\t28"
        let out = scrubbed(text, system: [fakeHit(text, "单元", .address, always: true)])
        #expect(out.text == "Block 2 [address]\t28")
        #expect(out.realAmountsChanged)
    }

    @Test func aSameValueTwiceOnALineWithARealCopyAndAShortfallTripsTheGuard() {
        // 3704 出现两份：`EUR 3704` 紧挨币种代码是真金额，IBAN 里的那份不是。抹掉 IBAN 之后少了一份，分不清掉的是哪一份：保守，算变了。
        let out = scrubbed("Betrag EUR 3704 Ref DE89 3704 0044 0532 0130 00")
        #expect(out.text == "Betrag EUR 3704 Ref [number]")
        #expect(out.realAmountsChanged)
    }

    @Test func aSameValueTwiceOnALineWithNoRealCopyMayLoseOne() {
        // 对照：两份都不是真金额（不带小数、不紧挨币种、左边没有总额字样），少了一份不算变。
        let out = scrubbed("Betrag EUR\tRef 3704 an DE89 3704 0044 0532 0130 00")
        #expect(out.text == "Betrag EUR\tRef 3704 an [number]")
        #expect(!out.realAmountsChanged)
    }

    // MARK: 第三处：中文地址「X 单元」、包含就算的字样

    @Test func aChineseAddressWithAUnitDoesNotTripTheGuard() {
        // 「单元」里的「元」让 `lineLooksMonetary` 把这一行当成币种行：3 / 2 / 501 都成了金额候选。它们不是真金额：
        // 不带小数、「元」在数字前面（只有数字后面的「元」才算币种记号）、左边没有总额字样。地址一抹，候选就变——不算金额变了。
        let text = "收货地址:3号楼2单元501室\n实付\t¥28.00"
        let out = scrubbed(text, system: [fakeHit(text, "3号楼2单元501室", .address, always: true)])
        #expect(out.text == "收货地址:[address]\n实付\t¥28.00")
        #expect(out.counts[.address] == 1)
        #expect(!out.realAmountsChanged)
    }

    @Test func aYuanAfterTheNumberStillCountsAsAnAmountMark() {
        // 对照：数字后面的「元」是真币种记号。这一笔被一个（假的）地址命中盖住 ⇒ 真金额没了 ⇒ 变了。
        let text = "实付 28元"
        let out = scrubbed(text, system: [fakeHit(text, "28元", .address, always: true)])
        #expect(out.text == "实付 [address]")
        #expect(out.realAmountsChanged)
    }

    @Test func aSumWordInsideAWordIsNotATotalWord() {
        // `Summerfield` 里有 SUMME：`moneyMentions` 把 14 当成「总额标签」旁边的数放了进来（isTotalish）。它不是真金额。
        let text = "Summerfield Road 14\nTOTAL\t£10.00"
        let out = scrubbed(text, system: [fakeHit(text, "Summerfield Road 14", .address, always: true)])
        #expect(out.text == "[address]\nTOTAL\t£10.00")
        #expect(!out.realAmountsChanged)
    }

    @Test func aVatInsideAWordIsNotADecoyWord() {
        // `Réservation` 里有 VAT：12 被当成诱饵行的数放了进来。地址一抹它没了，不算金额变了。
        let text = "Réservation 12 rue des Tilleuls\nMontant\t218,00 €"
        let out = scrubbed(text, system: [fakeHit(text, "12 rue des Tilleuls", .address, always: true)])
        #expect(out.text == "Réservation [address]\nMontant\t218,00 €")
        #expect(!out.realAmountsChanged)
    }

    @Test func aGermanCompoundTotalWordStillCountsAsATotalWord() {
        let out = scrubbed("Gesamtsumme\t1234 5678 9012")
        #expect(out.text == "Gesamtsumme\t[number]")
        #expect(out.realAmountsChanged, "Gesamtsumme 是总额字样：整词判据放不过复合词，列了例外")
    }

    // MARK: 造出来的付款页：抹前抹后金额候选一样

    private static let englishPage = """
        9:41
        <\tPayment details
        Paid to\tHarbour Lane Coffee
        £4.50
        Card\tVisa •••• 4821
        Date\t12 Oct 2026
        Receipt sent to anna.k @example.com
        Phone\t+44 20 7946 0123
        Ref\t4000 1234 5678 9012
        Done
        """

    private static let chinesePage = """
        14:32\t.ill 5G\t78
        <\t付款结果
        支付成功
        -38.00
        巷口咖啡
        付款方式\t零钱
        收货电话\t199 0000 7316
        交易单号\t4200001234202610095512345678
        支付时间\t2026年10月9日 14:31:52
        完成
        """

    @Test func theEnglishPageKeepsItsAmountCandidatesAndDates() {
        let out = scrubbed(Self.englishPage)
        #expect(out.text.contains("Receipt sent to [email]"))
        #expect(out.text.contains("Phone\t[phone]"))
        #expect(out.text.contains("Ref\t[number]"))
        #expect(!out.text.contains("7946"))
        #expect(!out.text.contains("4000 1234"))
        #expect(TransactionAIAnalyzer.amountChoices(in: out.text) == TransactionAIAnalyzer.amountChoices(in: Self.englishPage))
        #expect(TransactionAIAnalyzer.amountChoices(in: out.text) == ["4.50"])
        #expect(DraftAudit.printedDates(in: out.text) == DraftAudit.printedDates(in: Self.englishPage))
        #expect(out.text.contains("•••• 4821"), "遮住的卡号留着")
        #expect(out.text.contains("Harbour Lane Coffee"))
        #expect(!out.realAmountsChanged)
        #expect(ibanLikeTokensFollowedByRawDigits(in: out.text).isEmpty, "通用断言（P0-3）：「两字母 + 两数字」后面不跟原样的 ≥ 8 位数字")
    }

    @Test func theChinesePageKeepsItsAmountCandidatesAndDates() {
        let out = scrubbed(Self.chinesePage)
        #expect(out.text.contains("收货电话\t[phone]"))
        #expect(out.text.contains("交易单号\t[number]"))
        #expect(out.text.contains("-38.00"))
        #expect(TransactionAIAnalyzer.amountChoices(in: out.text) == TransactionAIAnalyzer.amountChoices(in: Self.chinesePage))
        #expect(TransactionAIAnalyzer.amountChoices(in: out.text) == ["38.00"])
        #expect(DraftAudit.printedDates(in: out.text) == DraftAudit.printedDates(in: Self.chinesePage))
        #expect(!out.realAmountsChanged)
        #expect(ibanLikeTokensFollowedByRawDigits(in: out.text).isEmpty, "通用断言（P0-3）：「两字母 + 两数字」后面不跟原样的 ≥ 8 位数字")
    }

    @Test func aCardNumberOnTheCurrencyLineKeepsTheRealAmountAndDoesNotTripTheGuard() {
        // `Card charged USD⇥4111 …`：USD 让这一行的四段整数成了候选，TAB 隔开不算紧挨 ⇒ 不是真金额；号码压过金额。
        let text = "Card charged USD\t4111 1111 1111 1111\nTOTAL\t$312.40"
        let out = scrubbed(text)
        #expect(out.text == "Card charged USD\t[number]\nTOTAL\t$312.40")
        #expect(!out.realAmountsChanged)
        #expect(ibanLikeTokensFollowedByRawDigits(in: out.text).isEmpty, "通用断言（P0-3）：「两字母 + 两数字」后面不跟原样的 ≥ 8 位数字")
        #expect(TransactionAIAnalyzer.amountChoices(in: out.text).contains("312.40"))
    }

    // MARK: 系统的数据识别（依赖模拟器；写成「这一类该抹」，机器归我们之后按实跑调）

    @Test func theSystemDetectorScrubsAddressesAndPhonesWithoutLabels() async {
        let uk = await Scrub.scrub("Flat 3, 18 Birchwood Avenue\nHexley HX4 2QT\nTOTAL\t£22.80")
        #expect(!uk.text.contains("Birchwood"), "该抹：英国地址（依赖系统数据识别）")
        #expect(uk.text.contains("£22.80"))
        #expect(uk.text.components(separatedBy: "\n").count == 3)

        let de = await Scrub.scrub("Rechnungsadresse\nAm Mühlbach 7\n34567 Beispielhausen\nGesamtsumme\t23,98 €")
        #expect(!de.text.contains("Mühlbach"), "该抹：德国地址（依赖系统数据识别）")
        #expect(de.text.contains("23,98 €"))
        #expect(!de.realAmountsChanged)

        let cn = await Scrub.scrub("收货人:小王\n地址:幸福路88弄6号1203室\n实付\t42.00")
        #expect(!cn.text.contains("幸福路"), "该抹：中文地址（依赖系统数据识别）")
        #expect(cn.text.contains("42.00"))

        let phone = await Scrub.scrub("Questions? Call us on 0113 496 0123")
        #expect(!phone.text.contains("496 0123"), "该抹：英国本地写法的电话，没有标签（依赖系统数据识别）")
    }

    @Test func theSystemDetectorNeverTakesAmountsDatesMaskedCardsOrUrls() async {
        let text = "Harbour Lane Coffee\nCard\tVisa •••• 4821\nPaid\t£1 234,56\n12 Oct 2026 09:41\nwww.harbourlane.example/receipt"
        let out = await Scrub.scrub(text)
        #expect(out.text.contains("£1 234,56"))
        #expect(out.text.contains("12 Oct 2026"))
        #expect(out.text.contains("•••• 4821"))
        #expect(out.text.contains("www.harbourlane.example/receipt"))
        #expect(!out.realAmountsChanged)
    }

    @Test func theAsyncEntryScrubsThePagesLikeTheCore() async {
        let english = await Scrub.scrub(Self.englishPage)
        #expect(!english.text.contains("anna.k"))
        #expect(!english.text.contains("7946"))
        #expect(!english.text.contains("4000 1234"))
        #expect(TransactionAIAnalyzer.amountChoices(in: english.text) == ["4.50"])

        let chinese = await Scrub.scrub(Self.chinesePage)
        #expect(!chinese.text.contains("7316"))
        #expect(!chinese.text.contains("4200001234"))
        #expect(TransactionAIAnalyzer.amountChoices(in: chinese.text) == ["38.00"])
    }

    @Test func scrubbingTwiceThroughTheSystemDetectorEqualsOnce() async {
        let once = await Scrub.scrub(Self.englishPage)
        let twice = await Scrub.scrub(once.text)
        #expect(once.text == twice.text)
    }
}
