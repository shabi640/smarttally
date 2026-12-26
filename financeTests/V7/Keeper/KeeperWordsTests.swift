//
//  KeeperWordsTests.swift
//  financeTests · v7 掌柜（P1-E7）
//
//  禁词（UI-SPEC §3.7：超支、失败、又、才、省着点；契约 §6：没有百分比、没有「超支 / 休业 / 评级 / 评分」）、
//  答案句模板的数字（15 屏原句 + 词典英文）、金额格式（契约 §6 的例子）、v7 判据层的几条纯函数。
//

import Testing
import Foundation
@testable import finance

@Suite(.v7Serial)
struct KeeperWordsTests {

    // MARK: - 禁词

    @Test func chineseForbiddenWordsGo() {
        let out = KeeperWords.sanitize("你又超支了，才 3 天就失败了，省着点花")
        #expect(!out.contains("超支"))
        #expect(!out.contains("失败"))
        #expect(!out.contains("又"))
        #expect(!out.contains("才"))
        #expect(!out.contains("省着点"))
        #expect(out.contains("多出"))
        #expect(KeeperWords.containsForbidden("你又超支了"))
    }

    @Test func wordsThatOnlyLookForbiddenStay() {
        // 「刚才」「人才」里的「才」不是副词。
        #expect(KeeperWords.sanitize("刚才那杯算人才吗") == "刚才那杯算人才吗")
        #expect(!KeeperWords.containsForbidden("比上月同期多 £6。这家店额度 £120 还剩 £46.20。"))
    }

    @Test func percentagesGo() {
        #expect(!KeeperWords.sanitize("电力用了 80% 了").contains("%"))
        #expect(!KeeperWords.sanitize("用了百分之八十").contains("百分之"))
        #expect(KeeperWords.containsForbidden("Power is 75 percent gone"))
    }

    @Test func englishForbiddenWordsGo() {
        let out = KeeperWords.sanitize("You failed again, over budget by £20. Cut back!")
        #expect(!out.lowercased().contains("fail"))
        #expect(!out.lowercased().contains("again"))
        #expect(!out.lowercased().contains("over budget"))
        #expect(!out.lowercased().contains("cut back"))
        #expect(out.contains("past the limit"))
    }

    @Test func outcomesAreSanitizedWholesale() {
        let answer = KeeperAnswer(k: "本月", big: "£10", text: "又超支了 50%", receiptIDs: [], chips: ["省着点"])
        guard case .answer(let a) = KeeperWords.sanitize(.answer(answer)) else { Issue.record("形状变了"); return }
        #expect(!KeeperWords.containsForbidden(a.text))
        #expect(!a.text.contains("%"))
        #expect(a.chips.allSatisfy { !$0.contains("省着点") })
    }

    // MARK: - 答案句模板（15 屏）

    @Test func answerSentenceChinese() {
        let s = KeeperCopy.answerText(count: 10, top: ("星巴克", 7), delta: 6, billingDay: 1,
                                      limit: 120, left: 46.2, code: "GBP", "zh-Hans")
        #expect(s == "10 张小票，星巴克 7 张。比上月同期多 £6。这家店额度 £120 还剩 £46.20。")
    }

    @Test func answerSentenceEnglish() {
        let s = KeeperCopy.answerText(count: 10, top: ("Starbucks", 7), delta: 6, billingDay: 1,
                                      limit: 120, left: 46.2, code: "GBP", "en")
        #expect(s == "10 receipts, 7 of them Starbucks. £6 more than the same time last month. Limit on this shop is £120, £46.20 left.")
    }

    @Test func answerSentenceBillingDayAndLess() {
        let s = KeeperCopy.answerText(count: 1, top: nil, delta: -12.4, billingDay: 20, limit: nil, left: nil,
                                      code: "GBP", "zh-Hans")
        #expect(s == "1 张小票。比上期同期少 £12。")
        let e = KeeperCopy.answerText(count: 1, top: nil, delta: nil, billingDay: 1, limit: nil, left: nil, code: "GBP", "en")
        #expect(e == "1 receipt.")
    }

    @Test func notificationAndAATemplates() {
        let aa = AASplitDraft.even(total: 96, people: 4, currency: "GBP")
        let line = KeeperCopy.aaLine(utterance: "Nando’s 96，四个人 AA", aa: aa, shop: "吃饭", code: "GBP", powerOn: true, "zh-Hans")
        // 18 屏原句（金额按小票格式印两位小数）。
        #expect(line == "「Nando’s 96，四个人 AA」—— 一共 £96.00，你的那份 £24.00 记进吃饭铺，电力也只扣 £24.00；另外三份记成 3 张欠条放进钱庄，谁还了点一下。")
    }

    // MARK: - 金额（契约 §6）

    @Test func money() {
        #expect(KeeperMoney.exact(49.5, "GBP") == "£49.50")
        #expect(KeeperMoney.whole(2097.79, "GBP") == "£2,098")
        #expect(KeeperMoney.signed(86, "GBP") == "+£86")
        #expect(KeeperMoney.signed(-6, "GBP") == "−£6")
        #expect(KeeperMoney.exact(1180, "JPY") == "¥1,180")
        #expect(KeeperMoney.exact(3404.2, "GBP") == "£3,404.20")
    }

    // MARK: - K1 ⑤：金额 / 日期转调设计层 `STMoney` / `STDates`，输出一个字不变

    /// 转调之前的写法原样抄一份（集成头 c597499d 的 `KeeperCopy.swift` `KeeperMoney`、`KeeperFormat.swift` 的金额 / 日期、
    /// `KeeperBankCopy.day`、`KeeperCopy.shortDate` / `monthAbbr`），拿来逐字对拍。
    private enum Legacy {
        static func symbol(_ code: String) -> String {
            switch code.uppercased() {
            case "GBP": return "£"
            case "USD": return "$"
            case "EUR": return "€"
            case "JPY", "CNY": return "¥"
            case "HKD": return "HK$"
            case "AUD": return "A$"
            case "CAD": return "C$"
            default: return code.uppercased() + " "
            }
        }

        static func number(_ value: Double, fractionDigits: Int) -> String {
            let f = NumberFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.numberStyle = .decimal
            f.usesGroupingSeparator = true
            f.groupingSeparator = ","
            f.groupingSize = 3
            f.decimalSeparator = "."
            f.minimumFractionDigits = fractionDigits
            f.maximumFractionDigits = fractionDigits
            f.roundingMode = .halfUp
            return f.string(from: NSNumber(value: value)) ?? String(value)
        }

        static func exact(_ value: Double, _ code: String) -> String {
            (value < 0 ? "−" : "") + symbol(code) + number(abs(value), fractionDigits: MoneyRounding.minorUnits(code))
        }

        static func whole(_ value: Double, _ code: String) -> String {
            (value < 0 ? "−" : "") + symbol(code) + number(abs(value).rounded(), fractionDigits: 0)
        }

        static func plain(_ value: Double) -> String { number(abs(value).rounded(), fractionDigits: 0) }

        static func signed(_ value: Double, _ code: String, whole useWhole: Bool = true) -> String {
            (value < 0 ? "−" : "+") + (useWhole ? whole(abs(value), code) : exact(abs(value), code))
        }

        /// `KeeperFormat.plain`（小票行右边那一列）。
        static func bare(_ value: Double, _ code: String) -> String {
            number(abs(value), fractionDigits: MoneyRounding.minorUnits(code))
        }

        static func monthDay(_ date: Date) -> String {
            let c = StreetClock.calendar.dateComponents([.month, .day], from: date)
            return String(format: "%02d.%02d", c.month ?? 0, c.day ?? 0)
        }

        static func clock(_ date: Date) -> String {
            let c = StreetClock.calendar.dateComponents([.hour, .minute], from: date)
            return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
        }

        static func monthAbbr(_ m: Int) -> String {
            ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"][max(0, min(11, m - 1))]
        }

        static func shortDate(_ date: Date, _ lang: String) -> String {
            let c = StreetClock.calendar.dateComponents([.month, .day], from: date)
            if lang.hasPrefix("zh") { return "\(c.month ?? 0).\(c.day ?? 0)" }
            return "\(c.day ?? 0) \(monthAbbr(c.month ?? 1))"
        }
    }

    /// `KeeperMoney` 五个函数、`KeeperFormat.plain / whole` 在 13 个币种写法（含小写、表外、空串）× 一串数
    /// （零、半分、.5 进位、负数、百万、1e12、超出 Int 的 1e19、NaN、∞）上与原实现逐字相同 ——
    /// 只有两处是 11-10 统一口径时**有意**改的：印出来全是 0 的数不带正负号（「£0」不是「+£0」，`onlyZeroSign` 放行）、
    /// KRW / INR 进了符号表（₩ / ₹；这里把 KRW 换成表外的 SEK 比，₩ 单独钉在下面）。
    @Test func keeperMoneyForwardsToSTMoneyByteForByte() {
        let codes = ["GBP", "gbp", "JPY", "EUR", "USD", "CNY", "HKD", "AUD", "CAD", "CHF", "SEK", "BHD", ""]
        func onlyZeroSign(_ old: String, _ new: String) -> Bool {
            new.contains("0") && !new.contains { $0 >= "1" && $0 <= "9" } && (old == "+" + new || old == "−" + new)
        }
        let values: [Double] = [0, 0.004, 0.005, 0.015, 0.5, 1.005, 2.5, 3.5, 24, 49.5, 73.8, 1180, 2097.49, 2097.5, 3404.2,
                                -6, -35, -0.5, -2097.5, 1_234_567.891, 999_999_999.995, 1e12, -1e12, 1e19, -1e19,
                                .nan, .infinity, -.infinity]
        var diffs: [String] = []
        for code in codes {
            if KeeperMoney.symbol(code) != Legacy.symbol(code) { diffs.append("symbol \(code)") }
            for v in values {
                if KeeperMoney.exact(v, code) != Legacy.exact(v, code) { diffs.append("exact \(v) \(code)") }
                if KeeperMoney.whole(v, code) != Legacy.whole(v, code) { diffs.append("whole \(v) \(code)") }
                let s = KeeperMoney.signed(v, code), ls = Legacy.signed(v, code)
                if s != ls && !onlyZeroSign(ls, s) { diffs.append("signed \(v) \(code)") }
                let se = KeeperMoney.signed(v, code, whole: false), lse = Legacy.signed(v, code, whole: false)
                if se != lse && !onlyZeroSign(lse, se) { diffs.append("signedExact \(v) \(code)") }
                if KeeperFormat.plain(v, code) != Legacy.bare(v, code) { diffs.append("KeeperFormat.plain \(v) \(code)") }
                if KeeperFormat.whole(v, code) != Legacy.whole(v, code) { diffs.append("KeeperFormat.whole \(v) \(code)") }
            }
        }
        for v in values where KeeperMoney.plain(v) != Legacy.plain(v) {
            diffs.append("plain \(v): \(KeeperMoney.plain(v)) ≠ \(Legacy.plain(v))")
        }
        if !diffs.isEmpty { Issue.record("和转调前不一样：\(diffs.joined(separator: "; "))") }
        // 几个钉死的样子（契约 §6 / 15 屏）。
        #expect(KeeperMoney.plain(1200) == "1,200")
        #expect(KeeperMoney.plain(-1199.5) == "1,200")
        #expect(KeeperFormat.plain(-35, "GBP") == "35.00")
        // 11-10 口径：零不带号、₩ 进表
        #expect(KeeperMoney.signed(0, "GBP") == "£0")
        #expect(KeeperMoney.signed(0.004, "GBP", whole: false) == "£0.00")
        #expect(KeeperMoney.symbol("KRW") == "₩")
        #expect(KeeperMoney.exact(1200, "KRW") == "₩1,200")
    }

    /// 日期：`KeeperFormat.monthDay / clock`、`KeeperBankCopy.day`（中英）、`KeeperCopy.shortDate`（中英）、`monthAbbr`
    /// 在跨年、月末、闰日、英国夏令时开始 / 结束那天（3.29 / 10.25）、夹具「现在」上与原实现逐字相同。
    @Test func keeperDatesForwardToSTDatesByteForByte() {
        let dates = [MockupFixture.date(2025, 12, 31, 23, 59), MockupFixture.date(2026, 1, 1, 0, 0),
                     MockupFixture.date(2026, 2, 28, 12, 0), MockupFixture.date(2028, 2, 29, 7, 5),
                     MockupFixture.date(2026, 3, 29, 0, 30), MockupFixture.date(2026, 3, 29, 3, 15),
                     MockupFixture.date(2026, 10, 25, 0, 45), MockupFixture.date(2026, 10, 25, 23, 59),
                     MockupFixture.date(2026, 11, 2, 9, 30), MockupFixture.now]
        var diffs: [String] = []
        for d in dates {
            if KeeperFormat.monthDay(d) != Legacy.monthDay(d) { diffs.append("monthDay \(d)") }
            if KeeperFormat.clock(d) != Legacy.clock(d) { diffs.append("clock \(d)") }
            for lang in ["zh-Hans", "en"] {
                if KeeperCopy.shortDate(d, lang) != Legacy.shortDate(d, lang) { diffs.append("shortDate \(lang) \(d)") }
                let bankDay = lang.hasPrefix("zh") ? Legacy.monthDay(d) : Legacy.shortDate(d, lang)
                if KeeperBankCopy.day(d, lang) != bankDay { diffs.append("KeeperBankCopy.day \(lang) \(d)") }
            }
        }
        for m in -1...14 where KeeperCopy.monthAbbr(m) != Legacy.monthAbbr(m) { diffs.append("monthAbbr \(m)") }
        if !diffs.isEmpty { Issue.record("和转调前不一样：\(diffs.joined(separator: "; "))") }
        #expect(KeeperBankCopy.day(MockupFixture.date(2026, 11, 2, 9, 30), "zh-Hans") == "11.02")
        #expect(KeeperBankCopy.day(MockupFixture.date(2026, 11, 2, 9, 30), "en") == "2 Nov")
        #expect(KeeperCopy.shortDate(MockupFixture.date(2026, 11, 2, 9, 30), "zh-Hans") == "11.2")
    }

    // MARK: - v7 判据层（纯函数）

    @Test func powerAndLimitRules() {
        #expect(KeeperRules.powerSet("这个月电力 1200") == 1200)
        #expect(KeeperRules.powerSet("power 1200 this month") == 1200)
        #expect(KeeperRules.powerSet("电力还剩 200") == nil)
        #expect(KeeperRules.powerSet("电费 68") == nil)
        #expect(KeeperRules.powerRemoval("不要电力了"))
        #expect(KeeperRules.powerRemoval("电力不要了"))
        #expect(KeeperRules.powerRemoval("remove power"))
        #expect(KeeperRules.powerQuery("电力还剩多少"))
        #expect(KeeperRules.powerQuery("power left?"))
        #expect(KeeperRules.limitSet("额度改成 £150") == 150)
        #expect(KeeperRules.limitSet("set limit to 150") == 150)
        #expect(KeeperRules.limitRemoval("这家店额度不要了"))
    }

    @Test func bankRules() {
        #expect(KeeperRules.incomeSource("工资 3200") == .salary)
        #expect(KeeperRules.incomeSource("妈妈转了 200") == .transfer)
        #expect(KeeperRules.incomePayer("妈妈转了 200") == "妈妈")
        #expect(KeeperRules.incomeSource("利息 4.2") == .interest)
        #expect(KeeperRules.borrowedFrom("问小王借了 500") == "小王")
        #expect(KeeperRules.borrowedFrom("borrowed 500 from Wang") == "Wang")
        #expect(KeeperRules.borrowedFrom("借给小李 200") == nil)
        #expect(KeeperRules.gotBackFrom("小李还了我 200") == "小李")
        #expect(KeeperRules.gotBackFrom("Li paid me back 200") == "Li")
        #expect(KeeperRules.repaidTo("还了 200") == "")
        #expect(KeeperRules.repaidTo("还给小王 200") == "小王")
        #expect(KeeperRules.repaidTo("paid Wang back 200") == "Wang")
    }

    @Test func aaStickerWarrantyRules() {
        #expect(KeeperRules.peopleCount("Nando's 96 四个人 AA") == 4)
        #expect(KeeperRules.peopleCount("split four ways") == 4)
        #expect(KeeperRules.strippingPeopleCount("Nando's 96 四个人 AA") == "Nando's 96 AA")
        #expect(KeeperRules.mentionsAA("Nando's 96 AA"))
        #expect(KeeperRules.stickerCommand("这个贴税") == .tax)
        #expect(KeeperRules.stickerCommand("刚才那笔报销") == .claim)
        #expect(KeeperRules.stickerCommand("Nando's 24.5 报税") == nil)
        #expect(KeeperRules.warrantyYears("洗衣机保两年") == 2)
        #expect(KeeperRules.warrantySubject("洗衣机保两年") == "洗衣机")
        #expect(KeeperRules.warrantyYears("2 year warranty") == 2)
    }

    @Test func shopAndFollowUpRules() {
        let shops = [KeeperRules.ShopName(canonical: "Coffee", zh: "咖啡", en: "Coffee"),
                     KeeperRules.ShopName(canonical: "Grocery", zh: "日用", en: "Grocery"),
                     KeeperRules.ShopName(canonical: "Fun", zh: "玩乐", en: "Fun")]
        #expect(KeeperRules.mentionedShop("这个月咖啡多少", shops: shops) == "Coffee")
        #expect(KeeperRules.mentionedShop("how much coffee this month", shops: shops) == "Coffee")
        #expect(KeeperRules.mentionedShop("that was funny", shops: shops) == nil)
        #expect(KeeperRules.targetShop("把上个月所有 Tesco 改成日用", shops: shops) == "Grocery")
        #expect(KeeperRules.ruleCommand("以后星巴克都记到咖啡", shops: shops)?.merchant == "星巴克")
        #expect(KeeperRules.ruleCommand("always put Pret in Coffee", shops: shops)?.shop == "Coffee")
        #expect(KeeperRules.isPeriodOnlyFollowUp("上个月呢"))
        #expect(KeeperRules.isPeriodOnlyFollowUp("and last month?"))
        #expect(!KeeperRules.isPeriodOnlyFollowUp("上个月咖啡多少"))
        #expect(KeeperRules.onlyMerchantFollowUp("只看星巴克") == "星巴克")
        #expect(KeeperRules.merchantFallback("星巴克 32") == "星巴克")
        #expect(KeeperRules.merchantFallback("Nando's 96 四个人 AA") == "Nando's")
        #expect(KeeperRules.merchantFallback("在 Pret 花了 5.2") == "Pret")
        #expect(KeeperRules.mentionsLanguageSwitch("换成法语"))
    }

    @Test func cutCapabilitiesAreRealKeys() {
        // 表里每个串都必须是一个真的 `CapabilityKey`（1.0 `AssistantRouterTests` 同一条纪律）。
        let keys = Set(CapabilityKey.allCases.map(\.rawValue))
        for key in KeeperRules.cutCapabilities { #expect(keys.contains(key)) }
        #expect(KeeperRules.elsewhere(forCapability: "recurringAdd") == .bills)
        #expect(KeeperRules.elsewhere(forCapability: "monthPeriodSet") == .billingDay)
    }
}
