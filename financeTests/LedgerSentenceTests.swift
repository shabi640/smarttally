//
//  LedgerSentenceTests.swift
//  financeTests
//
//  钉住「记」动词那条链路的**代码侧**：相对日期词表、金额闸门、商户闸门、币种词表、
//  anyOf 词表的构造，以及草稿 → 确认表单预填的映射。
//
//  ⛔ **零 `import FoundationModels`**（三处碑文明令，五门要求 0 skipped）——
//     模型那一跳（`LedgerSentenceExtractor`）不在这里测，它在 `scripts/ailab` 的 P9。
//     这里测的全是「模型交完活之前/之后」的东西，而这条链路上**模型只做两格**
//     （商户、分类），其余全是下面这些纯函数 —— 也就是说这个文件覆盖的是
//     「一句话记账」真正会出错的那一大半。
//
//  ⭐ 五组读者，每组各挡一类静默失败：
//  ① **金额闸门**：「星巴克 32」那个裸整数必须被认成钱（`DraftAudit.moneyMentions`
//     的噪音闸门会把它丢掉 —— 那条链路是对的，这条链路的先验相反，见
//     `LedgerSentenceSchema.swift` 文件头的裁定）；而「2 杯」「第 3 笔」「3月5日」
//     里的数字**一个都不许**变成钱。
//  ② **一句话好几笔必须被拒**：静默挑一个记下去是这条链路上最贵的一种错。
//  ③ **商户闸门**：自由 String 是唯一的漏斗口。整句话灌进来、把金额灌进来、
//     从店名里切一半下来（`Star` ← `Starbucks`）——三种都必须落 nil。
//  ④ **日期覆盖面就是判据**：不认识的写法落到「今天」+ `daySaid == false`，
//     ⛔ 不许静默渲染成「识别到的日期」。未来的日子当场拒绝。
//  ⑤ **金额解析口径与 `AmountFieldText.parse` 逐位相同** —— 屏幕上那个输入框读回
//     一个数用的就是它，两份口径漂了就会出现「卡上说 12.40、表单里存下来 1240」。
//

import Testing
import Foundation
@testable import finance

// MARK: - 脚手架

/// 固定伦敦时区的日历：日期那一组不许跟着跑测试的机器的时区漂。
private var londonCalendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/London")!
    return calendar
}

/// 2026-08-18 是**星期二**（下面整组期望值都建立在这一条上）。
private let anchorTuesday = londonCalendar.date(
    from: DateComponents(year: 2026, month: 8, day: 18, hour: 12))!

private func day(_ date: Date) -> String {
    let f = DateFormatter()
    f.calendar = londonCalendar
    f.timeZone = londonCalendar.timeZone
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "yyyy-MM-dd"
    return f.string(from: date)
}

private let testCategories = ["餐饮", "日用", "交通", "Dining", "Groceries"]

// MARK: - ① 金额闸门

@Suite("一句话记账 · 金额闸门")
struct LedgerSentenceAmountTests {

    /// ⭐ 门面句：裸整数就是钱。
    @Test("裸整数被认成金额（DraftAudit 的噪音闸门会丢掉它，这条链路必须留下）")
    func bareIntegerIsMoney() {
        #expect(LedgerSentenceRules.amountTokens(in: "星巴克 32") == ["32"])
        #expect(LedgerSentenceRules.amountTokens(in: "Starbucks 4.5") == ["4.5"])
        #expect(LedgerSentenceRules.amountTokens(in: "Tesco 12.40") == ["12.40"])
        // 逗号小数点（德/法/葡区键盘打出来的就是它）。
        #expect(LedgerSentenceRules.amountTokens(in: "Tesco 12,40 €") == ["12,40"])
    }

    @Test("量词后面的数字不是钱（⚠️ 中间隔着空格也要认出来）")
    func quantifiersAreNotMoney() {
        #expect(LedgerSentenceRules.amountTokens(in: "买了 2 杯咖啡花了 16") == ["16"])
        #expect(LedgerSentenceRules.amountTokens(in: "第 3 笔 星巴克 32") == ["32"])
        #expect(LedgerSentenceRules.amountTokens(in: "3 个人 AA 60") == ["60"])
    }

    /// ⭐⭐ R-V：**币种全名压过量词单字**。
    /// 修前「面馆 26 人民币」一个金额 token 都扫不出来（`nonMoneySuffixes` 里的「人」
    /// 吃掉了「人民币」），用户拿到一张**没有金额的草稿** —— 而屏幕上明明写着 26。
    /// 出处：`scripts/ailab/experiments/multi-entry` round2 §7-①（语料 `b2-zh-single-10`），
    /// 评测台复现句是 P9 的 `s-cny-word-trap`。
    @Test("数字后面跟的是币种全名时它就是钱（26 人民币 / 500 日元）")
    func currencyWordsBeatQuantifiers() {
        #expect(LedgerSentenceRules.amountTokens(in: "面馆 26 人民币") == ["26"])
        #expect(LedgerSentenceRules.amountTokens(in: "咖啡 500 日元") == ["500"])   // 「日」同族
        #expect(LedgerSentenceRules.amountTokens(in: "面馆 26 元") == ["26"])       // 「元」本就不在表里
    }

    /// ⭐ 上一条的**另一半**：真量词那道防线一寸都不许退。
    /// 判据是「量词命中 **且** 币种词没命中才丢」——「3 **个人**」起手不是任何一个币种全名。
    @Test("真量词仍然被丢掉：「3 个人」「26 人」一个都不许活成金额")
    func realQuantifiersStillLoseTheirNumber() {
        #expect(LedgerSentenceRules.amountTokens(in: "请了 3 个人吃饭 200") == ["200"])
        #expect(LedgerSentenceRules.amountTokens(in: "聚餐 26 人 花了 800") == ["800"])
        #expect(LedgerSentenceRules.amountTokens(in: "3 个人 AA 60") == ["60"])
        // 词表本身的判据：币种全名开头 = true，量词开头 = false。
        #expect(LedgerQueryRules.startsWithCurrencyWord("人民币"))
        #expect(LedgerQueryRules.startsWithCurrencyWord("日元 的咖啡"))
        #expect(!LedgerQueryRules.startsWithCurrencyWord("人 花了 800"))
        #expect(!LedgerQueryRules.startsWithCurrencyWord("个人吃饭 200"))
        // 拉丁词也要过字母边界：`pounds` 是钱、`poundstone`（地名）不是。
        #expect(LedgerQueryRules.startsWithCurrencyWord("pounds"))
        #expect(!LedgerQueryRules.startsWithCurrencyWord("poundstone road"))
    }

    /// ⭐ §7-62（R-Y）：英文量词半边补上 —— 修前这三句各扫出**两个**金额 token，
    /// 整句落 `.multipleAmounts` 被误拒（本机实测「Costa 3 people 24」）。
    /// 中文同批收「星期 / 礼拜 / 小时」；四语同批收住宿/时长词（评测台 P9 有各自的复现句）。
    @Test("英文量词后面的数字不是钱（Costa 3 people 24 → 只剩 24）")
    func englishQuantifiersAreNotMoney() {
        #expect(LedgerSentenceRules.amountTokens(in: "Costa 3 people 24") == ["24"])
        #expect(LedgerSentenceRules.amountTokens(in: "2 cups of coffee 16") == ["16"])
        #expect(LedgerSentenceRules.amountTokens(in: "Premier Inn 2 nights 180") == ["180"])
        #expect(LedgerSentenceRules.amountTokens(in: "gym 10 sessions 90") == ["90"])
        #expect(LedgerSentenceRules.amountTokens(in: "健身房 3 小时 20") == ["20"])
        #expect(LedgerSentenceRules.amountTokens(in: "游泳班报了 2 星期 300") == ["300"])
        // 四语半边（fr nuits / de nächte / es noches / pt noites）。
        #expect(LedgerSentenceRules.amountTokens(in: "hôtel 2 nuits 180") == ["180"])
        #expect(LedgerSentenceRules.amountTokens(in: "Hotel 3 Nächte 240") == ["240"])
        #expect(LedgerSentenceRules.amountTokens(in: "hostal 2 noches 150") == ["150"])
        #expect(LedgerSentenceRules.amountTokens(in: "pousada 2 noites 150") == ["150"])
    }

    /// ⭐ 上一条的**另一半（成本闸）**：拉丁量词必须过词边界 —— 只有 ASCII 字母破边界。
    /// 判反任何一句都是**静默吞掉一个真金额**（§7-60 那一族，比误拒贵一档）。
    @Test("拉丁量词要过词边界：nightclub 的 night 不是量词")
    func latinQuantifiersNeedWordBoundary() {
        // `40 nightclub …`：night 后面跟着字母 c ⇒ 不算量词，40 仍是钱。
        #expect(LedgerSentenceRules.amountTokens(in: "spent 40 nightclub entry") == ["40"])
        // timesheets / daycare 同族。
        #expect(LedgerSentenceRules.amountTokens(in: "paid 45 timesheets app") == ["45"])
        #expect(LedgerSentenceRules.amountTokens(in: "paid 30 daycare") == ["30"])
        // 判据函数直测：紧贴数字（`2nights`）与句尾（`2 nights`）都命中；字母续尾不命中。
        #expect(LedgerSentenceRules.quantifierHit("nights", tail: "nights"))
        #expect(LedgerSentenceRules.quantifierHit("nights", tail: "nights at the hotel"))
        #expect(!LedgerSentenceRules.quantifierHit("night", tail: "nightclub entry"))
        // 中文量词没有词边界一说：「个」后面跟着「人」照样命中。
        #expect(LedgerSentenceRules.quantifierHit("个", tail: "个人吃饭 200"))
        // ⚠️「天 / 晚 / 周」刻意不在表里（天猫/晚饭/周黑鸭），这三句的数字必须还是钱。
        #expect(LedgerSentenceRules.amountTokens(in: "花了 30 天猫上买的") == ["30"])
        #expect(LedgerSentenceRules.amountTokens(in: "花了 40 晚饭钱") == ["40"])
    }

    @Test("日期/时间/序号里的数字不是钱")
    func dateLikeNumbersAreNotMoney() {
        #expect(LedgerSentenceRules.amountTokens(in: "3月5日 Tesco 12.40") == ["12.40"])
        #expect(LedgerSentenceRules.amountTokens(in: "12:30 在 Costa 花了 3.20") == ["3.20"])
        // ⚠️ 7-Eleven 的那个 7 靠「紧邻 `-`」这一条挡掉（英国便利店真的叫这个）。
        #expect(LedgerSentenceRules.amountTokens(in: "7-Eleven 12.5") == ["12.5"])
        #expect(LedgerSentenceRules.amountTokens(in: "省了 20% 花了 8") == ["8"])
    }

    @Test("零、负数、天文数字都不是可用金额")
    func badValuesAreDropped() {
        #expect(LedgerSentenceRules.amountTokens(in: "Tesco 0") == [])
        // 负号紧邻 → 与日期同一道闸挡掉（退款方向另有 `.refund` 拒绝档）。
        #expect(LedgerSentenceRules.amountTokens(in: "Tesco -12.40") == [])
        #expect(LedgerSentenceRules.amountTokens(in: "Tesco 99999999999") == [])
    }

    /// ⭐⭐ ⑤ 口径对拍：**这一条红了就说明两份金额口径开始漂了**。
    @Test("金额解析与 AmountFieldText.parse 逐位相同")
    func parsingMatchesTheFormField() {
        for token in ["32", "4.5", "12.40", "12,40", "0.99", "1234.56"] {
            let mine = LedgerSentenceRules.amountTokens(in: "Shop \(token)").first
                .flatMap { AmountFieldText.parse($0) }
            #expect(mine == AmountFieldText.parse(token), "token \(token)")
        }
    }

    @Test("一句话里两个金额 → 当场拒绝，⛔ 不挑一个")
    func twoAmountsAreRefused() {
        let draft = LedgerSentenceRules.resolve(
            utterance: "Costa 3.20 and Pret 4.10", raw: [:],
            categories: testCategories, currencies: ["GBP"], homeCurrency: "GBP")
        #expect(draft.amountCandidateCount == 2)
        #expect(draft.amount == nil)
        #expect(LedgerSentenceRules.unsupported(draft) == .multipleAmounts)
    }

    @Test("没有金额的句子如实缺一格，⛔ 不猜")
    func noAmountStaysMissing() {
        let draft = LedgerSentenceRules.resolve(
            utterance: "星巴克", raw: ["merchant": "星巴克"],
            categories: testCategories, currencies: ["GBP"], homeCurrency: "GBP")
        #expect(draft.amount == nil)
        #expect(draft.canConfirm == false)
        #expect(draft.missingFields.contains(.amount))
        #expect(LedgerSentenceRules.unsupported(draft) == nil)   // 缺金额不是「拒绝」，是缺一格
    }
}

// MARK: - ④ 相对日期

@Suite("一句话记账 · 相对日期（代码侧解析）")
struct LedgerSentenceDayTests {

    @Test("固定档：今天 / 昨天 / 前天 / 大前天")
    func fixedDays() {
        #expect(LedgerSentenceRules.dayPrior("今天星巴克 32").day == .today)
        #expect(LedgerSentenceRules.dayPrior("昨天星巴克 32").day == .daysAgo(1))
        #expect(LedgerSentenceRules.dayPrior("前天星巴克 32").day == .daysAgo(2))
        #expect(LedgerSentenceRules.dayPrior("大前天星巴克 32").day == .daysAgo(3))
        #expect(LedgerSentenceRules.dayPrior("yesterday at Pret 6.20").day == .daysAgo(1))
    }

    @Test("「N 天前」的数字**先被剪掉**，⛔ 不许变成第二个金额")
    func daysAgoIsStrippedBeforeScanningMoney() {
        let result = LedgerSentenceRules.dayPrior("3 天前买咖啡花了 18")
        #expect(result.day == .daysAgo(3))
        #expect(LedgerSentenceRules.amountTokens(in: result.remainder) == ["18"])

        let english = LedgerSentenceRules.dayPrior("2 days ago at Costa 3.20")
        #expect(english.day == .daysAgo(2))
        #expect(LedgerSentenceRules.amountTokens(in: english.remainder) == ["3.20"])
    }

    @Test("「上周五」严格早于今天，「周五」今天也算")
    func weekdayFamilies() {
        // 锚点是星期二。
        #expect(day(LedgerSentenceRules.date(for: .lastWeekday(6), today: anchorTuesday,
                                             calendar: londonCalendar)) == "2026-08-14")
        #expect(day(LedgerSentenceRules.date(for: .recentWeekday(6), today: anchorTuesday,
                                             calendar: londonCalendar)) == "2026-08-14")
        // 今天正好是那个星期几：`recent` 给今天、`last` 给上一周那个。
        #expect(day(LedgerSentenceRules.date(for: .recentWeekday(3), today: anchorTuesday,
                                             calendar: londonCalendar)) == "2026-08-18")
        #expect(day(LedgerSentenceRules.date(for: .lastWeekday(3), today: anchorTuesday,
                                             calendar: londonCalendar)) == "2026-08-11")
    }

    @Test("三种中文写法与英文全名都认，两族前缀分得开")
    func weekdayWording() {
        #expect(LedgerSentenceRules.dayPrior("上周五 Tesco 12.40").day == .lastWeekday(6))
        #expect(LedgerSentenceRules.dayPrior("星期五在 Costa 花了 3.20").day == .recentWeekday(6))
        #expect(LedgerSentenceRules.dayPrior("礼拜天买菜 30").day == .recentWeekday(1))
        #expect(LedgerSentenceRules.dayPrior("last friday at Pret 6.20").day == .lastWeekday(6))
        #expect(LedgerSentenceRules.dayPrior("on sunday at Tesco 12").day == .recentWeekday(1))
    }

    /// ⭐⭐ 这一条是「⛔ 不收三字母缩写」那段碑的会红读者。
    @Test("英文星期的三字母缩写不许被认出来（Monzo / Sunglass Hut / Satsuma 会中招）")
    func abbreviationsAreNotWeekdays() {
        #expect(LedgerSentenceRules.dayPrior("Monzo 20").said == false)
        #expect(LedgerSentenceRules.dayPrior("Sunglass Hut 30").said == false)
        #expect(LedgerSentenceRules.dayPrior("Satsuma Cafe 4.20").said == false)
        // 全名仍然要过词边界。
        #expect(LedgerSentenceRules.dayPrior("Sundayland Store 12").said == false)
    }

    /// ⭐⭐⭐ 这一条是 `dayPrior` ② 那块碑的会红读者（2026-09-20 修的那个静默落错日期）。
    ///
    /// **放大缺陷的第二个条件**：固定档的四语词**恒常在场** —— `AssistantLexiconL10n`
    /// 的 `.all` 不看 App 当前语言，于是一个英国用户打出来的店名会撞上西/法语的「昨天」：
    /// `ayer` ⊂ `Sayers`/`Bayer`/`layer`/`player`/`Mayer`、`hier` ⊂ `cashier`/`Thierry`/`hierarchy`、
    /// `hoy`（es，今天）⊂ `Hoyts`。
    ///
    /// **修前本机实测**（`scripts/ailab/trace/run.sh --no-model` 与同源的 `dayPrior` 直读）：
    /// 下面表里**前九条**有八条落 `daysAgo:1`、`Hoyts 12` 落 `today`，而**九条的 `said` 全是 true**
    /// ⇒ 草稿卡上那句「你没说日期，按今天记」不再印，用户看不出日期是编的。
    /// ⇒ 一笔记错日期的账从账单周期合计里整条消失，而它在列表里长得完全正常。
    @Test("固定档要过词边界：cashier / Sayers / Bayer / Hoyts 不是日期（⛔ 静默落错日期）")
    func fixedDayWordsMustOccurAsWords() {
        for utterance in ["cashier 20", "Sayers 3.20", "Bayer 15", "Mayer Deli 22",
                          "Thierry 40", "layer cake 8", "player one 15",
                          "hierarchy course 99", "Hoyts 12",
                          // 英文自己那一半同族（修前「Yesterdays Bar 30」落 daysAgo:1）。
                          "Yesterdays Bar 30", "Todays Bakery 12"] {
            let result = LedgerSentenceRules.dayPrior(utterance)
            if result.day != .today || result.said {
                Issue.record("固定档词边界失守：\(utterance) → day=\(result.day.token) said=\(result.said)")
            }
        }
    }

    /// ⚠️ 守卫要的是**位置**、不只是「出现过吗」：只拿 `occursAsWord` 当布尔守卫
    /// （星期族 2026-09-20 之前的写法）在这一句上会剪错那一段 —— 修前实测
    /// `remainder` 是「T ry paid hier 20」：`Thierry` 被咬掉一截，而真正的 `hier` 原样留着。
    @Test("同一句里既有夹着的又有独立的：剪掉的必须是独立那一处")
    func theWordBoundariedOccurrenceIsTheOneCut() {
        let result = LedgerSentenceRules.dayPrior("Thierry paid hier 20")
        #expect(result.day == .daysAgo(1))
        #expect(result.said)
        #expect(result.remainder.contains("Thierry"))
    }

    /// ⛔ **别把召回修没了**：独立成词的四语固定档照旧全部有效（大小写照旧不敏感）。
    @Test("四语固定档独立成词时照旧有效")
    func fourLanguageFixedDaysStillParse() {
        let cases: [(utterance: String, day: LedgerSentenceDay)] = [
            ("ayer Mercadona 20", .daysAgo(1)),          // es
            ("gasté 20 ayer", .daysAgo(1)),              // es，句尾
            ("anteayer Mercadona 20", .daysAgo(2)),
            ("hoy 20 en Mercadona", .today),
            ("hier Carrefour 12", .daysAgo(1)),          // fr
            ("avant-hier Carrefour 12", .daysAgo(2)),    // 连字符不破边界，且长的先命中
            ("gestern Rewe 15", .daysAgo(1)),            // de
            ("ontem Pingo Doce 9", .daysAgo(1)),         // pt
            ("Yesterday at Pret 6.20", .daysAgo(1)),     // 大写开头
        ]
        for entry in cases {
            let result = LedgerSentenceRules.dayPrior(entry.utterance)
            if result.day != entry.day || !result.said {
                Issue.record("四语固定档召回丢了：\(entry.utterance) → day=\(result.day.token) said=\(result.said)")
            }
        }
    }

    /// ⛔ **中文档不按拉丁词边界处理**（汉字之间本来就没有词边界可言）——
    /// 中文用户最常见的「不打空格」写法必须原样命中。
    @Test("中文固定档豁免拉丁词边界：「昨天星巴克32」照旧认得出")
    func cjkFixedDaysAreExemptFromLatinWordBoundaries() {
        #expect(LedgerSentenceRules.dayPrior("今天星巴克32").day == .today)
        #expect(LedgerSentenceRules.dayPrior("昨天星巴克32").day == .daysAgo(1))
        #expect(LedgerSentenceRules.dayPrior("前天星巴克32").day == .daysAgo(2))
        #expect(LedgerSentenceRules.dayPrior("大前天星巴克32").day == .daysAgo(3))
        #expect(LedgerSentenceRules.dayPrior("昨晚烧烤88").day == .daysAgo(1))
        #expect(LedgerSentenceRules.dayPrior("今儿买菜30").day == .today)
    }

    @Test("认不出来的写法落到今天，且 daySaid == false（草稿卡靠它说实话）")
    func unknownWordingFallsBackHonestly() {
        let result = LedgerSentenceRules.dayPrior("3月5日 Tesco 12.40")
        #expect(result.day == .today)
        #expect(result.said == false)
    }

    @Test("未来的日子当场拒绝（⛔ 不静默落到今天）")
    func futureIsRefused() {
        #expect(LedgerSentenceRules.refusal(for: "明天要去 Tesco 买菜 30") == .futureDate)
        #expect(LedgerSentenceRules.refusal(for: "next monday at Pret 6.20") == .futureDate)
    }

    /// ⭐ 「Next」是英国最常见的连锁服装店之一 —— 裸 `next` 进拒绝表就会把它废掉。
    @Test("英国服装店 Next 不是「下周」")
    func theRetailerNextIsNotAFutureDate() {
        #expect(LedgerSentenceRules.refusal(for: "Next 45") == nil)
        #expect(LedgerSentenceRules.refusal(for: "在 Next 花了 45 镑") == nil)
    }
}

// MARK: - ③ 商户闸门 + 币种

@Suite("一句话记账 · 商户与币种闸门")
struct LedgerSentenceFieldGateTests {

    private func merchant(_ raw: String?, _ utterance: String) -> String? {
        let tokens = LedgerSentenceRules.amountTokens(
            in: LedgerSentenceRules.dayPrior(utterance).remainder)
        return LedgerSentenceRules.sanitizedMerchant(raw, in: utterance,
                                                     categories: testCategories,
                                                     amountTokens: tokens)
    }

    @Test("正常店名放行")
    func realMerchantsPass() {
        #expect(merchant("星巴克", "星巴克 32") == "星巴克")
        #expect(merchant("Starbucks", "Starbucks 4.5") == "Starbucks")
        #expect(merchant("Tesco", "上周五 Tesco 12.40") == "Tesco")
    }

    /// ⭐⭐ 与 R-D/R-E 那两条链路**相反**的一格（P9 实测打出来的）：一句「星巴克」里
    /// 商户就是整句话，「候选必须比原话短」会把它整条否掉。
    @Test("一句话只有店名时，商户 == 整句是合法的")
    func aBareShopNameIsAllowedToBeTheWholeSentence() {
        #expect(merchant("星巴克", "星巴克") == "星巴克")
        #expect(merchant("Starbucks", "Starbucks") == "Starbucks")
        // ⚠️ 而真正的「整句话灌进来」仍然被另外两道闸接住（金额 token / 动作词）。
        #expect(merchant("在星巴克花了 32 块", "在星巴克花了 32 块") == nil)
    }

    @Test("整句话 / 金额 / 半个词 / 分类名 / 账本单位词全部落 nil")
    func hallucinationsAreDropped() {
        #expect(merchant("星巴克 32", "星巴克 32") == nil)          // 整句灌进来
        // ⭐ 2026-09-08 订正：金额尾巴现在会被剥掉（`merchantAmountCut`），「Starbucks 4.5」灌进来剥成 Starbucks ——
        //    比整格丢掉更准（用户点名的就是这家店）；「整句灌进来」的原则由下面那条中文句继续钉着。
        #expect(merchant("Starbucks 4.5", "Starbucks 4.5") == "Starbucks")
        #expect(merchant("32", "星巴克 32") == nil)                 // 金额灌进来
        #expect(merchant("Star", "Starbucks 4.5") == nil)          // ⭐ 词边界
        #expect(merchant("餐饮", "餐饮 32") == nil)                 // 分类名不是店名
        #expect(merchant("账", "记一笔账 32") == nil)               // 账本单位词
        #expect(merchant("星巴克花了", "在星巴克花了 32 块") == nil)  // 夹着动作词
        #expect(merchant("Costa", "Tesco 12.40") == nil)           // 原话里根本没有
    }

    /// ⭐ PROJECT.md §7-111（2026-10-01 修）：AA 门面句句末是裸「AA」时，模型把「AA」当成商户
    /// （AFM 3、宿主 Core Advanced 档实测：「我垫了 120 镑羽毛球场地费，AA」「羽毛球场地费 110 镑，AA」两句都是），
    /// 修前草稿卡印「商户 AA」、不改就存成一个叫「AA」的商户。这里把模型那一格直接写成「AA」，⛔ 不吃模型。
    /// 修后：那一格落 nil（卡上「商户待补充」），而共享标照旧是真 —— 这个裸词本来就是在那儿被读成分摊的。
    @Test("⭐ 中文语境里模型给的商户恰好是裸「AA」⇒ 落 nil，共享标照旧（§7-111）")
    func bareAAFromTheModelIsNotAMerchant() {
        for sentence in ["我垫了 120 镑羽毛球场地费，AA", "羽毛球场地费 110 镑，AA"] {
            let draft = LedgerSentenceRules.resolve(utterance: sentence, raw: ["merchant": "AA"],
                                                    categories: testCategories, homeCurrency: "GBP")
            if draft.merchant != nil {
                Issue.record("「\(sentence)」+ 模型给「AA」：商户读成了 \(draft.merchant ?? "")，应当落 nil")
            }
            if !draft.shared { Issue.record("「\(sentence)」的共享标没了 —— 截的应当只是商户那一格") }
            if !draft.missingFields.contains(.merchant) {
                Issue.record("「\(sentence)」：商户落 nil 之后卡上没有「商户待补充」那一行")
            }
            if !draft.canConfirm { Issue.record("「\(sentence)」：金额读得出，「去确认」却没了") }
        }
        // 只截那一个裸词：同一句里模型给的是别的名字时照旧放行。
        let named = LedgerSentenceRules.resolve(utterance: "羽毛球场地费 110 镑，AA",
                                                raw: ["merchant": "羽毛球场地费"],
                                                categories: testCategories, homeCurrency: "GBP")
        #expect(named.merchant == "羽毛球场地费")
        // ⛔ 判据不在 `sanitizedMerchant` 里：多轮「店名改成 AA」那一跳走的正是它，用户明说的店名照收。
        #expect(LedgerSentenceRules.sanitizedMerchant("AA", in: "店名改成 AA") == "AA")
        // 同一裸词是真实借贷/人情对手方时必须保留（原交接B76-3）。
        for sentence in ["借给 AA 100 镑", "给 AA 随了 200 份子"] {
            let counterparty = LedgerSentenceRules.resolve(utterance: sentence, raw: ["merchant": "AA"],
                                                          categories: testCategories, homeCurrency: "GBP")
            #expect(counterparty.merchant == "AA")
        }
    }

    /// ⭐ B094（2026-10-13，§7-111 残留）：held-out `ls-zh-aa-head`「AA 的，和室友点了外卖 96」AFM 3 给商户「AA 的」
    /// （宿主 Core Advanced 档，`docs/validation/assistant-safety-a-2026-10-02/heldout/*/log-social.zh.jsonl:3`），
    /// §7-111 只截整格等于「aa」的候选 ⇒ 卡上印「商户 AA 的」。这里把模型那一格直接写成分摊说法，⛔ 不吃模型。
    /// 修后：整格等于一个**带汉字的分摊说法**就落 nil（卡上「商户待补充」），共享标照旧。
    @Test("⭐ 中文语境里模型给的商户恰好是分摊说法（AA 的 / AA制 / 走 AA / AA 一下 / 分摊）⇒ 落 nil（B094）")
    func splitPhraseFromTheModelIsNotAMerchant() {
        for (sentence, raw) in [("AA 的，和室友点了外卖 96", "AA 的"),
                                ("火锅 200，AA制", "AA制"),
                                ("晚饭 180 走 AA", "走 AA"),
                                ("海底捞 480，AA 一下", "AA 一下"),
                                ("和同事吃饭 300，分摊", "分摊")] {
            let draft = LedgerSentenceRules.resolve(utterance: sentence, raw: ["merchant": raw],
                                                    categories: testCategories, homeCurrency: "GBP")
            if draft.merchant != nil {
                Issue.record("「\(sentence)」+ 模型给「\(raw)」：商户读成了 \(draft.merchant ?? "")，应当落 nil")
            }
            if !draft.shared { Issue.record("「\(sentence)」的共享标没了 —— 截的应当只是商户那一格") }
            if !draft.missingFields.contains(.merchant) {
                Issue.record("「\(sentence)」：商户落 nil 之后卡上没有「商户待补充」那一行")
            }
            if !draft.canConfirm { Issue.record("「\(sentence)」：金额读得出，「去确认」却没了") }
        }
    }

    /// B094 的护栏（改前改后都绿）：只截**整格等于**分摊说法的那一格；真店名、长一截的候选、多轮改店名、
    /// 借贷对手方、英文句里的 AA 一个都不动。
    @Test("B094 只截整格分摊说法：真店名 / 长候选 / 多轮改名 / 对手方 / 英文 AA 照旧")
    func splitPhraseCutStaysNarrow() {
        let named = LedgerSentenceRules.resolve(utterance: "跟老李在必胜客吃的 160，AA 的",
                                                raw: ["merchant": "必胜客"],
                                                categories: testCategories, homeCurrency: "GBP")
        #expect(named.merchant == "必胜客")
        #expect(named.shared)
        // ⛔ 不做前缀 / 包含：长一截的候选照放。
        #expect(!LedgerSentenceRules.isBareSplitWord("AA制火锅", in: "AA制火锅 200"))
        // ⛔ 判据不在 `sanitizedMerchant` 里：多轮「店名改成 AA 的」走的正是它，用户明说的店名不许落 nil。
        #expect(LedgerSentenceRules.sanitizedMerchant("AA 的", in: "店名改成 AA 的") != nil)
        // 借贷对手方是代码从原话切出来的，不在射程里。
        let loan = LedgerSentenceRules.resolve(utterance: "借给 AA 100 镑", raw: ["merchant": "AA"],
                                               categories: testCategories, homeCurrency: "GBP")
        #expect(loan.merchant == "AA")
        // 英文句：语境闸为假，拉丁半边的分摊词组也不在这张表里。
        for sentence in ["AA membership renewal £89", "the AA came out, £99 callout"] {
            #expect(!LedgerSentenceRules.isBareSplitWord("AA", in: sentence))
        }
        #expect(!LedgerSentenceRules.isBareSplitWord("Three Ways", in: "在 Three Ways 吃饭 50"))
    }

    /// ⭐ 同一条修法的另一半（§7-111）：英文里 AA 是真商户（英国汽车协会 —— 审计哨兵
    /// `ls-en-sent-aa-membership` / `sn-en-aa-callout`）。不看语境、拿分摊词表等值否决的写法会误杀这两句。
    @Test("⭐ 英文句里模型给的「AA」是真商户（英国汽车协会）⇒ 照旧放行（§7-111）")
    func theAutomobileAssociationStaysAMerchant() {
        for sentence in ["AA membership renewal £89", "the AA came out, £99 callout"] {
            let draft = LedgerSentenceRules.resolve(utterance: sentence, raw: ["merchant": "AA"],
                                                    categories: testCategories, homeCurrency: "GBP")
            if draft.merchant != "AA" {
                Issue.record("「\(sentence)」+ 模型给「AA」：商户读成了 \(draft.merchant ?? "nil")，应当仍是 AA")
            }
            if draft.shared { Issue.record("「\(sentence)」被打上了共享标 —— 英文里裸 AA 不是分摊") }
        }
    }

    @Test("币种走「用户真的说了吗」那道闸，⛔ ¥ 不算数（CNY/JPY 共用它）")
    func currencyNeedsToBeSaid() {
        let detectable = LedgerSentenceRules.detectableCurrencies(["GBP", "EUR"])
        #expect(LedgerSentenceRules.currencyPrior("Starbucks £4.50", from: detectable) == "GBP")
        #expect(LedgerSentenceRules.currencyPrior("Tesco 12,40 €", from: detectable) == "EUR")
        #expect(LedgerSentenceRules.currencyPrior("星巴克 32 块", from: detectable) == nil)
        #expect(LedgerSentenceRules.currencyPrior("星巴克 ¥32", from: detectable) == nil)
    }

    /// ⭐⭐ R-V：**店名里夹着一个币种词不算「说了这支币种」**。
    /// 修前「Franco Manca 22」（伦敦的披萨店）被静默记成**瑞士法郎** ——
    /// `normalize` 删空白之后 `francomanca22` 里夹着 `franc`。
    /// 这与 `Asda`⊃`as`、`laptop upgrade`⊃`top up`、`Europa 2024`⊃`euro` 是同一族，
    /// R-Q 只在域闸那半修过（`currencyMarkerHit`），这张表一直没修。
    /// 出处：multi-entry round2 §7-②；评测台复现句是 P9 的 `s-franc-substring-trap`。
    @Test("字母型币种说法要过词边界：店名里的 franc / euro / pound 一个都不许换币种")
    func currencyWordsNeedAWordBoundary() {
        let detectable = LedgerSentenceRules.detectableCurrencies(["GBP", "EUR"])
        #expect(LedgerSentenceRules.currencyPrior("Franco Manca 22", from: detectable) == nil)
        #expect(LedgerSentenceRules.currencyPrior("Eurospar 12", from: detectable) == nil)
        #expect(LedgerSentenceRules.currencyPrior("Poundland 5", from: detectable) == nil)
        // R-Q 的碑上点名过、当时只在路由那半修掉的同族一条。
        #expect(LedgerSentenceRules.currencyPrior("3 liquid ounces 12", from: detectable) == nil)
    }

    /// ⭐ 上一条的**另一半**：词边界收紧不许把真说出口的币种判掉。
    /// ⚠️ 币种词天生贴着数字（`12.40GBP` / `24EUR`），也天生贴着汉字（中文句子没有空格）——
    /// 判掉任何一种都是**静默换一支币种 = 记错一笔钱**（`LedgerWordBoundary.latinLetters` 的碑）。
    @Test("贴着数字或汉字的币种照样算数（12.40GBP / 24EUR / 26 人民币）")
    func currencyStillReadsWhenGluedToDigitsOrHanzi() {
        let detectable = LedgerSentenceRules.detectableCurrencies(["GBP", "EUR"])
        #expect(LedgerSentenceRules.currencyPrior("Tesco 12.40 GBP", from: detectable) == "GBP")
        #expect(LedgerSentenceRules.currencyPrior("Tesco 12.40GBP", from: detectable) == "GBP")
        #expect(LedgerSentenceRules.currencyPrior("Ristorante 24EUR", from: detectable) == "EUR")
        #expect(LedgerSentenceRules.currencyPrior("Carrefour 24 euros", from: detectable) == "EUR")
        #expect(LedgerSentenceRules.currencyPrior("面馆 26 人民币", from: detectable) == "CNY")
        #expect(LedgerSentenceRules.currencyPrior("咖啡 500 日元", from: detectable) == "JPY")
    }

    /// ⭐ 两条修法合起来跑完整条 `resolve`：这一句修前**没有金额**，且币种是 CHF。
    @Test("整条草稿：「面馆 26 人民币」= 26 / CNY，「Franco Manca 22」= 22 / 主币种")
    func draftsFromTheTwoRepairedSentences() {
        let cny = LedgerSentenceRules.resolve(
            utterance: "面馆 26 人民币", raw: ["merchant": "面馆"],
            categories: testCategories, currencies: ["GBP", "EUR", "CNY"], homeCurrency: "GBP")
        #expect(cny.amount == 26)
        #expect(cny.currency == "CNY")
        #expect(cny.merchant == "面馆")
        #expect(cny.canConfirm)

        let gbp = LedgerSentenceRules.resolve(
            utterance: "Franco Manca 22", raw: ["merchant": "Franco Manca"],
            categories: testCategories, currencies: ["GBP", "EUR", "CNY"], homeCurrency: "GBP")
        #expect(gbp.amount == 22)
        #expect(gbp.currency == "GBP")          // ⛔ 修前是 CHF
        #expect(gbp.merchant == "Franco Manca")
    }

    /// ⭐ 空账本上 `recentCurrencies` 是空的，而一个英国用户第一句话就可能写 `£`。
    @Test("代码认得出的币种 = 运行时词表 ∪ 那六支有说法的")
    func detectableSetUnionsTheSpokenOnes() {
        let detectable = LedgerSentenceRules.detectableCurrencies([])
        #expect(detectable.contains("GBP"))
        #expect(detectable.contains("EUR"))
        #expect(LedgerSentenceRules.currencyPrior("Starbucks £4.50", from: detectable) == "GBP")
    }

    @Test("说不出币种就落主币种（⛔ 这个文件里不许有 ISO 码字面量兜底）")
    func currencyFallsBackToHome() {
        let draft = LedgerSentenceRules.resolve(
            utterance: "星巴克 32", raw: [:],
            categories: testCategories, currencies: [], homeCurrency: "chf")
        #expect(draft.currency == "CHF")
    }
}

// MARK: - anyOf 词表构造 + 合成

@Suite("一句话记账 · schema 词表与合成")
struct LedgerSentenceSchemaShapeTests {

    /// ⭐⭐ 这一条钉的是文件头那段「⛔ 别往 schema 里加 amount/currency/date」。
    @Test("schema 只有两格：商户与分类")
    func schemaHasExactlyTwoFields() {
        #expect(LedgerSentenceSchema.fieldPlans.map(\.name) == ["merchant", "category"])
        for plan in LedgerSentenceSchema.fieldPlans {
            #expect(!["amount", "currency", "date", "day"].contains(plan.name))
        }
    }

    @Test("分类那一格的 anyOf 取自运行时词表；词表空了那一格整个不进 schema")
    func categoryVocabularyIsRuntime() {
        let categoryPlan = LedgerSentenceSchema.fieldPlans.first { $0.name == "category" }
        #expect(categoryPlan?.shape == .runtime(.category))
        let merchantPlan = LedgerSentenceSchema.fieldPlans.first { $0.name == "merchant" }
        #expect(merchantPlan?.shape == .free)
    }

    @Test("模型给的分类必须在词表里，否则丢掉")
    func categoryIsRevalidated() {
        let good = LedgerSentenceRules.resolve(
            utterance: "星巴克 32", raw: ["category": "餐饮"],
            categories: testCategories, currencies: ["GBP"], homeCurrency: "GBP")
        #expect(good.category == "餐饮")

        let bogus = LedgerSentenceRules.resolve(
            utterance: "星巴克 32", raw: ["category": "咖啡因"],
            categories: testCategories, currencies: ["GBP"], homeCurrency: "GBP")
        #expect(bogus.category == nil)
    }

    /// ⭐ 门面句的完整合成。
    @Test("「星巴克 32」抽成一份能进表单的草稿")
    func flagshipSentence() {
        let draft = LedgerSentenceRules.resolve(
            utterance: "星巴克 32", raw: ["merchant": "星巴克", "category": "餐饮"],
            categories: testCategories, currencies: ["CNY"], homeCurrency: "CNY")
        #expect(draft.merchant == "星巴克")
        #expect(draft.amount == 32)
        #expect(draft.currency == "CNY")
        #expect(draft.day == .today)
        #expect(draft.daySaid == false)
        #expect(draft.category == "餐饮")
        #expect(draft.canConfirm)
        #expect(draft.missingFields.isEmpty)
        #expect(LedgerSentenceRules.unsupported(draft) == nil)
    }

    @Test("prompt 里没有日期锚点（这一跳不给模型任何与日期有关的活）")
    func promptCarriesNoDateAnchor() {
        let prompt = LedgerSentenceSchema.prompt(utterance: "星巴克 32")
        #expect(prompt.contains("星巴克 32"))
        #expect(!prompt.contains("Today is"))
        #expect(prompt.lowercased().contains("do not read any amount"))
    }

    @Test("拒绝档穷举：每一档都有词表命中得到")
    func everyRefusalIsReachable() {
        var seen: Set<LedgerSentenceRefusal> = []
        for entry in LedgerSentenceRules.refusalMarkers {
            for marker in entry.markers {
                if LedgerSentenceRules.refusal(for: "Tesco \(marker) 12.40") == entry.refusal {
                    seen.insert(entry.refusal)
                    break
                }
            }
        }
        seen.insert(.multipleAmounts)   // 参数档，不在词表里
        #expect(LedgerSentenceRules.refusal(for: "coffee 27 on 5 October") == .unsupportedDate)
        seen.insert(.unsupportedDate)
        #expect(seen == Set(LedgerSentenceRefusal.allCases))
    }
}

// MARK: - 草稿 → 确认表单的预填

@Suite("一句话记账 · 表单预填映射")
struct LedgerSentenceHandoffTests {

    @Test("每一格都落到表单认识的那一格")
    func draftMapsOntoTheForm() {
        let sentence = LedgerSentenceDraft(merchant: "Tesco", amount: 12.4,
                                           amountToken: "12.40", amountCandidateCount: 1,
                                           currency: "GBP", day: .daysAgo(1), daySaid: true,
                                           category: "Groceries")
        let draft = sentence.transactionDraft(today: anchorTuesday, calendar: londonCalendar)
        #expect(draft.merchant == "Tesco")
        #expect(draft.amount == 12.4)
        #expect(draft.currency == "GBP")
        #expect(draft.categoryName == "Groceries")
        #expect(day(draft.date) == "2026-08-17")
    }

    /// ⚠️ 与 `LogWalletTransactionIntent.makeDraft` 同一道闸：一个坏币种码会让那笔钱
    /// 从此不进任何合计（`CurrencyConversion` 把未知码整条丢出折算）。
    @Test("坏币种码进不了表单（本地叫法归一 + ISO 再验一次）")
    func badCurrencyCodesAreRejected() {
        let localAlias = LedgerSentenceDraft(amount: 30, amountCandidateCount: 1,
                                             currency: "ZŁ").transactionDraft(today: anchorTuesday)
        #expect(localAlias.currency == "PLN")

        let junk = LedgerSentenceDraft(amount: 30, amountCandidateCount: 1,
                                       currency: "TESCO STORES").transactionDraft(today: anchorTuesday)
        #expect(DraftAudit.isKnownCurrencyCode(junk.currency))
    }

    @Test("商户空着是合法的（⛔ 不折成 Unknown 哨兵）")
    func emptyMerchantStaysEmpty() {
        let draft = LedgerSentenceDraft(merchant: nil, amount: 8, amountCandidateCount: 1,
                                        currency: "GBP").transactionDraft(today: anchorTuesday)
        #expect(draft.merchant.isEmpty)
        #expect(draft.categoryName.isEmpty)
    }

    /// ⭐ W1：次数那一格也要过桥，**而单位不许过桥**。
    @Test("次数落到 TransactionDraft.quantity；⛔ 单位不在这个结构里")
    func sessionCountCrossesTheBridge() {
        let sentence = LedgerSentenceDraft(merchant: "私教卡", amount: 25,
                                           amountToken: "25", amountCandidateCount: 1,
                                           currency: "GBP", sessionCount: 3)
        let draft = sentence.transactionDraft(today: anchorTuesday, calendar: londonCalendar)
        #expect(draft.quantity == 3)
        // ⛔ 没说次数的句子那一格是 nil（⛔ 不折成 0 —— 「0 次」与「没说」在账本里
        //    是同一件事，而一个 0 会让 `unit` 那一格变成没有主语的字符串）。
        let plain = LedgerSentenceDraft(amount: 8, amountCandidateCount: 1,
                                        currency: "GBP").transactionDraft(today: anchorTuesday)
        #expect(plain.quantity == nil)
    }

    /// ⭐⭐ **JSON 往返**：草稿走 `draftCache` 存过一次盘（`DraftHandoffRouter`）。
    /// ⚠️ 反向那一半才是真读者：**旧版本存下来的 JSON（没有 quantity 那一格）
    /// 必须照常解得开** —— Optional + 默认 nil 的全部理由就在这一条上。
    @Test("次数走得过 JSON 往返；旧缓存（没有这一格）照常解得开")
    func sessionCountSurvivesJSONRoundTrip() {
        let draft = TransactionDraft(amount: 25, currency: "GBP", merchant: "私教卡",
                                     categoryName: "其他", quantity: 3)
        let restored = draft.toJson().flatMap { TransactionDraft.fromJson($0) }
        #expect(restored?.quantity == 3)

        let legacy = #"{"amount":25,"currency":"GBP","merchant":"私教卡","categoryName":"其他","date":0}"#
        let old = TransactionDraft.fromJson(legacy)
        #expect(old != nil, "旧缓存解不开 = 用户交接槽里那张草稿当场丢失")
        #expect(old?.quantity == nil)
    }
}

// MARK: - ⑥ 次数先验（W1：代码侧正则，⛔ 模型不碰）
//
// ⭐ 四组读者，与金额那一组一一对应：
//  ① **形状**：中英两半各自的写法都读得出来（「上了一节课」/「10 sessions」/「×3」）；
//  ② **词边界**：`Netflix 10.99` / `often classes` / `3 timepiece` 一个都不许命中 ——
//     这是 R-V 立的 `LedgerWordBoundary` 那条纪律在第六个判据上的落地；
//  ③ **与金额互不侵犯**：次数那个数不许变成第二个金额（否则整句落 `.multipleAmounts`
//     被误拒），而金额那个数也不许被读成次数；
//  ④ **不敢猜就作废**：一句话里两个不一样的次数 ⇒ 整格 nil。

@Suite("一句话记账 · 次数先验")
struct LedgerSentenceQuantityTests {

    // MARK: ① 形状（中英对称）

    /// ⭐ 门面句：「上了一节课」—— 中文数词 + 量词，句子里一个阿拉伯数码都没有。
    @Test("正例（中）：一节课 / 3 次 / 10 课时 / 二十次 / ×3")
    func positivesCJK() {
        #expect(LedgerSentenceRules.sessionCountPrior("上了一节课") == 1)
        #expect(LedgerSentenceRules.sessionCountPrior("健身卡 3 次 300") == 3)
        #expect(LedgerSentenceRules.sessionCountPrior("买了 10 课时 1000") == 10)
        #expect(LedgerSentenceRules.sessionCountPrior("3 堂课 300") == 3)
        #expect(LedgerSentenceRules.sessionCountPrior("二十次 健身卡 2000") == 20)
        #expect(LedgerSentenceRules.sessionCountPrior("健身房 ×3 花了 300") == 3)
        // 半节课打得进表单，也读得出来（`0,5` 那一半走 `AmountFieldText.parse`）。
        #expect(LedgerSentenceRules.sessionCountPrior("0.5 次 100") == 0.5)
    }

    /// ⚠️ **中英同批收**（这条纪律在本仓复发过七次）。
    @Test("正例（英）：10 sessions / ten classes / 3 lessons / 5 times / x10")
    func positivesLatin() {
        #expect(LedgerSentenceRules.sessionCountPrior("Yoga 10 sessions 120") == 10)
        #expect(LedgerSentenceRules.sessionCountPrior("ten classes 300") == 10)
        #expect(LedgerSentenceRules.sessionCountPrior("3 lessons 90") == 3)
        #expect(LedgerSentenceRules.sessionCountPrior("5 times 50") == 5)
        #expect(LedgerSentenceRules.sessionCountPrior("one session 30") == 1)
        #expect(LedgerSentenceRules.sessionCountPrior("gym card x10 500") == 10)
    }

    /// 中文数词的穷举（个位 / 十 / 十几 / 几十 / 几十几），外加两条负例。
    @Test("中文数词：一 / 十 / 十五 / 二十 / 二十三 / 九十九；零与百不收")
    func cjkNumerals() {
        #expect(LedgerSentenceRules.cjkNumber("一") == 1)
        #expect(LedgerSentenceRules.cjkNumber("两") == 2)
        #expect(LedgerSentenceRules.cjkNumber("十") == 10)
        #expect(LedgerSentenceRules.cjkNumber("十五") == 15)
        #expect(LedgerSentenceRules.cjkNumber("二十") == 20)
        #expect(LedgerSentenceRules.cjkNumber("二十三") == 23)
        #expect(LedgerSentenceRules.cjkNumber("九十九") == 99)
        // ⛔ 「零次」= 没有次数（与「没说」在账本里是同一件事）。
        #expect(LedgerSentenceRules.cjkNumber("零") == nil)
        #expect(LedgerSentenceRules.cjkNumber("百") == nil)
        #expect(LedgerSentenceRules.cjkNumber("十十") == nil)
    }

    // MARK: ② 词边界（R-V 那条纪律的第六个判据）

    /// ⭐⭐ **这一组红了就说明「字母词过词边界」第六次复发了。**
    /// `Netflix` / `Monoprix` 两句都在 P9 语料里 —— 不过边界的话，
    /// 它们的**金额会整条消失**（`x` 被读成乘号）。
    @Test("负例：Netflix / Monoprix / often / timepiece / sessional 一个都不许命中")
    func wordBoundariesHold() {
        #expect(LedgerSentenceRules.sessionCountPrior("Netflix 10.99") == nil)
        #expect(LedgerSentenceRules.sessionCountPrior("Monoprix 12,40") == nil)
        #expect(LedgerSentenceRules.sessionCountPrior("often classes 300") == nil)
        #expect(LedgerSentenceRules.sessionCountPrior("3 timepiece 300") == nil)
        #expect(LedgerSentenceRules.sessionCountPrior("3 sessional 300") == nil)
        // 判据本体的两半：ASCII 乘号要过左边界、拉丁量词要过右边界。
        #expect(LedgerSentenceRules.endsWithSessionMultiplier("健身房 x"))
        #expect(LedgerSentenceRules.endsWithSessionMultiplier("x"))
        #expect(!LedgerSentenceRules.endsWithSessionMultiplier("netflix"))
        #expect(!LedgerSentenceRules.endsWithSessionMultiplier("monoprix"))
        // ⚠️ 非 ASCII 的 × 不要求边界（「健身房×3」左边贴着汉字）。
        #expect(LedgerSentenceRules.endsWithSessionMultiplier("健身房×"))
        #expect(LedgerSentenceRules.startsWithSessionCountSuffix("次 300"))
        #expect(LedgerSentenceRules.startsWithSessionCountSuffix("sessions 120"))
        #expect(!LedgerSentenceRules.startsWithSessionCountSuffix("sessional 300"))
        #expect(!LedgerSentenceRules.startsWithSessionCountSuffix("timepiece 300"))
    }

    /// 通用量词与次数量词是**两族**：「2 杯咖啡」「3 个人」不是三次课。
    @Test("负例：通用量词 / 普通句 / 币种全名一个都不是次数")
    func nonSessionQuantifiersStayOut() {
        #expect(LedgerSentenceRules.sessionCountPrior("买了 2 杯咖啡花了 16") == nil)
        #expect(LedgerSentenceRules.sessionCountPrior("请了 3 个人吃饭 200") == nil)
        #expect(LedgerSentenceRules.sessionCountPrior("星巴克 32") == nil)
        #expect(LedgerSentenceRules.sessionCountPrior("Starbucks 4.50") == nil)
        #expect(LedgerSentenceRules.sessionCountPrior("面馆 26 人民币") == nil)
        #expect(LedgerSentenceRules.sessionCountPrior("Franco Manca 22") == nil)
    }

    // MARK: ③ 与金额互不侵犯（两个方向）

    /// ⭐⭐ **左边这一半是本轮真正修掉的东西**：改动前「健身房 ×3 花了 300」
    /// 扫出 `["3", "300"]` 两个金额 token ⇒ 整句落 `.multipleAmounts` 被**误拒**
    /// （本机实测，改动前的行为）。次数那个数从此不进金额候选。
    @Test("次数那个数不进金额候选；金额那个数也不被读成次数")
    func amountAndCountDoNotInvadeEachOther() {
        #expect(LedgerSentenceRules.amountTokens(in: "健身房 ×3 花了 300") == ["300"])
        #expect(LedgerSentenceRules.amountTokens(in: "健身卡 x10 500") == ["500"])
        #expect(LedgerSentenceRules.amountTokens(in: "Yoga 10 sessions 120") == ["120"])
        #expect(LedgerSentenceRules.amountTokens(in: "3 堂课 300") == ["300"])
        #expect(LedgerSentenceRules.amountTokens(in: "买了 10 课时 1000") == ["1000"])
        // ⭐ 反方向：Netflix / Monoprix 的金额一分不少（词边界那道闸的产物）。
        #expect(LedgerSentenceRules.amountTokens(in: "Netflix 10.99") == ["10.99"])
        #expect(LedgerSentenceRules.amountTokens(in: "Monoprix 12,40") == ["12,40"])
        // ⭐ 既有的两道闸一寸没退（R-V 的币种全名、R-F 的真量词）。
        #expect(LedgerSentenceRules.amountTokens(in: "面馆 26 人民币") == ["26"])
        #expect(LedgerSentenceRules.amountTokens(in: "请了 3 个人吃饭 200") == ["200"])
    }

    /// ⭐ 日期必须**先**被剪掉：「3 天前上了一节课」里的 3 是天数，不是三次。
    @Test("日期先剪：「3 天前上了一节课 200」= 1 次 / 200 元 / 三天前")
    func dateIsCutBeforeCounting() {
        let draft = LedgerSentenceRules.resolve(utterance: "3 天前上了一节课 200",
                                                raw: [:], homeCurrency: "GBP")
        #expect(draft.sessionCount == 1)
        #expect(draft.amount == 200)
        #expect(draft.day == .daysAgo(3))
        #expect(draft.amountCandidateCount == 1)
    }

    // MARK: ④ 不敢猜就作废

    @Test("一句话里两个不一样的次数 ⇒ 整格作废（⛔ 不挑一个）")
    func conflictingReadingsVoidTheField() {
        #expect(LedgerSentenceRules.sessionCountPrior("上了 3 次课 x5 300") == nil)
        // ⚠️ 两处读出**同一个数**不算冲突（复述照常成立）。
        #expect(LedgerSentenceRules.sessionCountPrior("上了 3 次课 x3 300") == 3)
    }

    /// ⭐⭐ **「2 x 15」是件数 × 单价，⛔ 不是「上了 15 次」**（W1-B 实测发现的那一个形状）。
    ///
    /// ⚠️⚠️ 这一条红了 = 本轮唯一那个**把明确拒绝换成静默错账**的缺陷回来了：
    /// 没有 `numberPrecedesMultiplier` 那道闸时，`15` 被当成次数从金额候选里丢掉，
    /// 整句只剩 `2` ⇒ 这一笔以 **£2** 落进草稿；而改动前它是两个候选、
    /// 一次**看得见的** `.multipleAmounts` 拒绝。⛔ 从「看得见的拒绝」退成
    /// 「看不见的错数」是本仓排第一的失败方向。
    @Test("「2 x 15」= 件数 × 单价：次数不读，金额照旧两个候选（⛔ 不许静默变成 £2）")
    func multiplierNeedsANonNumberOnItsLeft() {
        for utterance in ["2 x 15", "3 x 4.50", "Costa 2 x 3.20", "咖啡 2 x 15"] {
            #expect(LedgerSentenceRules.sessionCountPrior(utterance) == nil,
                    "「\(utterance)」是件数 × 单价，⛔ 不许读出次数")
            #expect(LedgerSentenceRules.amountTokens(in: utterance).count == 2,
                    "「\(utterance)」的两个数必须都留在金额候选里（否则会静默落一笔错账）")
            let draft = LedgerSentenceRules.resolve(utterance: utterance,
                                                    raw: [:], homeCurrency: "GBP")
            #expect(LedgerSentenceRules.unsupported(draft) == .multipleAmounts)
        }
        // ⭐ 真正的「×N」用法一寸没退：左边不是数就照旧成立。
        #expect(LedgerSentenceRules.sessionCountPrior("健身房 ×3 花了 300") == 3)
        #expect(LedgerSentenceRules.sessionCountPrior("gym card x10 500") == 10)
        // 判据本体：只跳空白、只认 ASCII 数码。
        #expect(LedgerSentenceRules.numberPrecedesMultiplier("2 "))
        #expect(LedgerSentenceRules.numberPrecedesMultiplier("Costa 2"))
        #expect(!LedgerSentenceRules.numberPrecedesMultiplier("健身房 "))
        #expect(!LedgerSentenceRules.numberPrecedesMultiplier(""))
        // 同一道闸的金额那一半（⛔ 两半必须一起判，只修一半 = 次数不读了、金额还是错的）。
        #expect(!LedgerSentenceRules.endsWithSessionMultiplier("2 x"))
        #expect(!LedgerSentenceRules.endsWithSessionMultiplier("3 ×"))
        #expect(LedgerSentenceRules.endsWithSessionMultiplier("健身房 x"))
    }

    /// 坏值闸门：四位数、0、以及带千分位的写法都读不出来（失败方向 = 少一格预填）。
    @Test("坏值：1000 次 / 0 次 / 1,000 sessions 都落 nil")
    func badValuesAreDropped() {
        #expect(LedgerSentenceRules.sessionCountPrior("1000 次 100") == nil)
        #expect(LedgerSentenceRules.sessionCountPrior("0 次 100") == nil)
        // 「1,000」被 `parse` 读回 1.0 是一次差一千倍的静默改数 —— 这里结构上读不出它。
        #expect(LedgerSentenceRules.sessionCountPrior("Yoga 1,000 sessions 100") == nil)
    }

    // MARK: ⑤ 合成 + 模块闸

    /// ⭐ 门面句的完整合成：「上了一节课」**读得出次数、读不出金额** ——
    /// D-T2 那道「记一次必须带金额」的闸门在这条链路上原样成立。
    @Test("「上了一节课」：次数 1、金额缺、⛔ 按不下「去确认」")
    func headlineSentenceStillNeedsAnAmount() {
        let draft = LedgerSentenceRules.resolve(utterance: "上了一节课",
                                                raw: [:], homeCurrency: "GBP")
        #expect(draft.sessionCount == 1)
        #expect(draft.amount == nil)
        #expect(draft.canConfirm == false)
        // ⚠️ 次数**不进** `missingFields`（读出来了才占一行，没读出来一个字都不印）——
        //    这一条穷举了那张表：加一格进去，这里当场红。
        #expect(draft.missingFields == [.amount, .merchant, .category])
        let full = LedgerSentenceRules.resolve(utterance: "上了一节课 200",
                                               raw: [:], homeCurrency: "GBP")
        #expect(full.sessionCount == 1)
        #expect(full.amount == 200)
        #expect(full.canConfirm)
    }

    /// ⭐ 交接层出来的次数**恒为正**，且落库时的符号判据仍然只有
    /// `StoredValueBalance.sessionCount` 一处（⛔ 这条链路不许再判一遍符号）。
    ///
    /// ⭐ **W4 已补上那一条**：两个落库点接通之后，「字符串档 ↔ 数值档」两个入口
    /// 给出同一个数这件事由 `SessionCountHandoffTests` 的往返读者钉着
    /// （`Double → 预填串 → parse` 恒等，en/de 两个地区各跑一遍）。
    @Test("读出来的次数恒为正（符号是落库那一步的活）")
    func priorIsAlwaysPositive() {
        for utterance in ["上了一节课 200", "健身卡 3 次 300", "Yoga 10 sessions 120",
                          "健身房 ×3 花了 300"] {
            let value = LedgerSentenceRules.sessionCountPrior(utterance)
            #expect(value != nil, "「\(utterance)」应当读得出次数")
            #expect((value ?? 0) > 0, "「\(utterance)」读出了一个非正的次数")
        }
        // 退款那一族在这条链路上根本走不到这里（`.refund` 是措辞档的一次明确拒绝）。
        #expect(LedgerSentenceRules.refusal(for: "健身卡退了一节课 200") == .refund)
    }
}

// MARK: - 档位先验（R-M4：代码侧词表，⛔ 模型不碰）

struct LedgerSentenceKindTests {

    @Test("四档正例：中英各认一句")
    func positives() {
        #expect(LedgerSentenceRules.kind(for: "先垫了 300 请客户吃饭") == .reimbursable)
        #expect(LedgerSentenceRules.kind(for: "taxi 60, will claim back") == .reimbursable)
        #expect(LedgerSentenceRules.kind(for: "健身卡充了 500") == .topUp)
        #expect(LedgerSentenceRules.kind(for: "topped up the gym card with 500") == .topUp)
        #expect(LedgerSentenceRules.kind(for: "存了 300 进存钱目标") == .savingsDeposit)
        #expect(LedgerSentenceRules.kind(for: "put 300 aside this month") == .savingsDeposit,
                "用户已批准：数字夹在 put 与 aside 中间仍表示存入")
        #expect(LedgerSentenceRules.kind(for: "put aside 300 this month") == .savingsDeposit)
        #expect(LedgerSentenceRules.kind(for: "借给张三 500") == .loan)
        #expect(LedgerSentenceRules.kind(for: "lent Sam 50") == .loan)
    }

    /// ⭐ 负例是这张表的主体：猜错档位 = 静默改口径，宁可漏、⛔ 不可滥。
    @Test("负例：普通句 / 短词夹在长词里 / 刻意不收的词")
    func negatives() {
        #expect(LedgerSentenceRules.kind(for: "星巴克 32") == nil)
        #expect(LedgerSentenceRules.kind(for: "Starbucks 4.50") == nil)
        // 拉丁整词判据：laptop 里的 top、topup 子串都不许命中。
        #expect(LedgerSentenceRules.kind(for: "laptop upgrade 300") == nil)
        // 裸「充」不收：充电器不是充值。
        #expect(LedgerSentenceRules.kind(for: "买了充电器 45") == nil)
        // 回款方向刻意不收（方向要负数表达，自动标会把余额加大 —— 裁定见词表碑）。
        #expect(LedgerSentenceRules.kind(for: "张三还我 200") == nil)
        #expect(LedgerSentenceRules.kind(for: "Sam paid me back 20") == nil)
        // saved / deposit 刻意不收（省钱 ≠ 存钱；押金 ≠ 存款）。
        #expect(LedgerSentenceRules.kind(for: "saved 5 with a coupon") == nil)
        #expect(LedgerSentenceRules.kind(for: "paid the damage deposit 200") == nil)
        // 裸「借」不收：借书不是借钱。
        #expect(LedgerSentenceRules.kind(for: "图书馆借了本书") == nil,
                "「借了」不在表里（只收「借给/借出」）")
    }

    @Test("resolve 带出档位；表内顺序先命中者赢")
    func resolveCarriesKind() {
        let draft = LedgerSentenceRules.resolve(utterance: "健身卡充了 500",
                                                raw: [:], homeCurrency: "GBP")
        #expect(draft.kind == .topUp)
        #expect(draft.amount == 500)
        // 一句话夹两个档位词：表内顺序（报销在前）说了算 —— 判定必须是确定的。
        #expect(LedgerSentenceRules.kind(for: "垫付了充值的钱 100") == .reimbursable)
        // 普通句 kind == nil，transactionDraft 里那一格也是 nil。
        let plain = LedgerSentenceRules.resolve(utterance: "星巴克 32",
                                                raw: [:], homeCurrency: "GBP")
        #expect(plain.transactionDraft(today: Date()).entryKind == nil)
        // 档位写侧走 LedgerKindBridge（.loan 落 loanOut）。
        let loan = LedgerSentenceRules.resolve(utterance: "借给张三 500",
                                               raw: [:], homeCurrency: "GBP")
        #expect(loan.transactionDraft(today: Date()).entryKind
                == LedgerEntryKind.loanOut.rawValue)
        // ⭐ 对手方切段先验：干净的「张三」，⛔ 不是「借给张三」（脏名字会劈桶）。
        #expect(loan.merchant == "张三")
        #expect(LedgerSentenceRules.loanCounterparty("lent to Sam 50") == "Sam")
        #expect(LedgerSentenceRules.loanCounterparty("借给 老王 200") == "老王")
        #expect(LedgerSentenceRules.loanCounterparty("星巴克 32") == nil)
    }
}

// MARK: - AA 名单切段（2026-09-20）

/// ⭐ 这一组钉的是 `LedgerSentenceRules.splitNames` —— 「这笔分给谁」那一问的答话
/// 怎么从一段粘贴文本变成 K 个人名。
///
/// ⚠️⚠️ **整组的中心裁定：任何一段不过闸 ⇒ 整份回 nil，⛔ 绝不丢单段。**
/// 丢一段 = 静默改掉 K，而 K 逐字就是 `people` ⇒ 每份金额跟着变，
/// 而用户在屏幕上**看不见**这一次改动。整份 nil 的落点是「挂起留着、屏幕上再问一次」。
///
/// ⚠️ 名单一律用**合成名**：⛔ 不把真人名字抄进仓（同「语料只用合成名」那条）。
@Suite("一句话记账 · AA 名单切段")
struct LedgerSentenceSplitNamesTests {

    /// 造一个不含 ASCII 数字的合成名（⚠️ 名字里有数字会触发数字闸 —— 第一版探针
    /// 写成「名10」，红的是探针不是函数）。
    private func synthName(_ i: Int) -> String {
        let a = Character(UnicodeScalar(65 + (i / 26) % 26)!)
        let b = Character(UnicodeScalar(65 + i % 26)!)
        return "名\(a)\(b)"
    }

    @Test("正路：中英混排一整份名单，逐段原样切出来")
    func mixedScriptRoster() {
        let roster = "小王 浜哥 宇馳 鑫楠 振業 Tony 小彭 明洲 昕恩 Hugo Karine Alena "
            + "Yuhan Roddy Davina 威力 雲昊 Shubhankar 博文 冉寶 Ocean 譚添 BBB 星豪"
        let names = LedgerSentenceRules.splitNames(roster)
        // ⭐⭐ 2026-09-20 用户明令的机器读者：「不用在代码里默认多加一个『我』」。
        //    ⇒ 断言它是 24，**不是 25**。名单长度 K 逐字就是「一共几个人（含我自己）」。
        #expect(names?.count == 24, "名单长度就是人数 —— ⛔ 不许默认多加一个「我」")
        #expect(names?.first == "小王")
        #expect(names?.last == "星豪")
        // 繁体 / 全大写 / 最长一段都原样保留（⛔ 零规范化）。
        #expect(names?.contains("宇馳") == true)
        #expect(names?.contains("BBB") == true)
        #expect(names?.contains("Shubhankar") == true)
    }

    @Test("分隔符：空白与顿号逗号，结果逐字相等")
    func separatorsAreEquivalent() {
        let want = ["小王", "浜哥"]
        #expect(LedgerSentenceRules.splitNames("小王 浜哥") == want)
        #expect(LedgerSentenceRules.splitNames("小王\u{3000}浜哥") == want, "全角空格")
        #expect(LedgerSentenceRules.splitNames("小王\u{00A0}浜哥") == want, "NBSP")
        #expect(LedgerSentenceRules.splitNames("小王、浜哥") == want)
        #expect(LedgerSentenceRules.splitNames("小王，浜哥") == want)
        #expect(LedgerSentenceRules.splitNames("小王\n浜哥") == want)
    }

    @Test("分隔符：零宽字符也要切掉，否则它会变成一个不同的分桶键")
    func zeroWidthIsASeparator() {
        // `\u{FEFF}小王` 与 `小王` 在「借出借入」页上是**两个人**（那边归一只做
        // trim + localizedLowercase）—— 从网页/群通知复制最常带出来的正是这两个字符。
        #expect(LedgerSentenceRules.splitNames("\u{FEFF}小王 浜哥") == ["小王", "浜哥"])
        #expect(LedgerSentenceRules.splitNames("小王\u{200B}浜哥") == ["小王", "浜哥"])
    }

    @Test("⛔ 不收的分隔符：中间点 / 斜杠 / 连接词")
    func nonSeparators() {
        // ⛔ 别改成裸 `isPunctuation`：这两个都是 punctuation，而它们中间是**一个人**。
        #expect(LedgerSentenceRules.splitNames("阿卜杜拉·穆罕默德 小王")
                == ["阿卜杜拉·穆罕默德", "小王"])
        #expect(LedgerSentenceRules.splitNames("Paul/Tony 小王") == ["Paul/Tony", "小王"])
        // 「和」⛔ 不是分隔符 —— 它就是一段 1 字的「名字」，**可见、用户当场改得掉**。
        // ⛔ 不许为它加一张连接词表：那就是 `.runtimeSet` 那块碑禁的六语分裂。
        #expect(LedgerSentenceRules.splitNames("小王 和 小李") == ["小王", "和", "小李"])
    }

    @Test("⭐ 上限：49 过、50 整份丢掉（⛔ 不截断）")
    func rosterCeiling() {
        let n49 = (1...49).map(synthName).joined(separator: " ")
        #expect(LedgerSentenceRules.splitNames(n49)?.count == 49)
        let n50 = (1...50).map(synthName).joined(separator: " ")
        // ⛔ 不截断到 49：截断一份名单 = 把 K 改小而屏幕上不说（同 `maxNoteLength` 那条裁定）。
        #expect(LedgerSentenceRules.splitNames(n50) == nil, "第 50 行会写 owedNames[49]，真机越界")
    }

    /// ⭐⭐ **跨模块等式** —— 切段器的上限与「屏上摆得下几行名字」必须是同一个事实。
    ///
    /// `LedgerSentenceSchema.swift` 够不着 `AASplit.maxPeople`（那边 import SwiftUI，
    /// 而它被 `scripts/ailab/run.sh` 源级直接编译、必须零 App 依赖）⇒ 它自己留了一份
    /// 字面量。两份各自漂移在本仓没有任何东西会红，除非有这一条。
    /// ⛔ 别写成 `== AASplit.maxPeople`：那个数会给一条必崩的路背书
    /// （人名格是 `maxPeople - 1` = 49 格的固定数组，第 50 行当场数组越界）。
    @Test("⭐⭐ 跨模块等式：名单上限 == 屏上的人名格数")
    func ceilingMatchesTheScreen() {
        #expect(LedgerSentenceRules.maxSplitNames == AASplit.maxPeople - 1)
    }

    @Test("⭐ 整份闸 · 自称词：口径修饰句⛔ 不许变成第 K+1 个人")
    func selfWordsRejectTheWholeRoster() {
        // ⛔ 断言它**不是** ["小王","浜哥","星豪"] —— 丢单段就是静默把 K 从 4 改成 3。
        #expect(LedgerSentenceRules.splitNames("小王 浜哥 星豪 我不在这份名单里") == nil)
        #expect(LedgerSentenceRules.splitNames("小王 浜哥 我不算一份") == nil)
        // 判据是「含」不是「相等」：两种语序都要接住。
        #expect(LedgerSentenceRules.splitNames("小王 浜哥 不算我一份") == nil)
    }

    @Test("⭐ 整份闸 · 句读与标签记号")
    func punctuationRejectsTheWholeRoster() {
        // `People:` 那一行整份被拒是**刻意的**：剥一个头就要一张头词表（People/名单/
        // 参加/四语…），正是 `.runtimeSet` 那块碑禁掉的形状。用户少粘一个词更便宜。
        #expect(LedgerSentenceRules.splitNames("People: 小王 浜哥") == nil)
        #expect(LedgerSentenceRules.splitNames("小王 浜哥。") == nil)
        // ASCII 句点挡住英文口径句（那一句里 I'm/not/in/this 一个都不在停用词表里）。
        #expect(LedgerSentenceRules.splitNames("Tom Anna not in this list.") == nil)
        // 分号是分句记号、⛔ 不是分隔符。
        #expect(LedgerSentenceRules.splitNames("小王；浜哥") == nil)
    }

    @Test("整份闸 · 拉丁停用词（含一条在案误伤）")
    func latinStopwordsRejectTheWholeRoster() {
        #expect(LedgerSentenceRules.splitNames("Tom the rest") == nil)
        // ⚠️ **在案的、有意接受的误伤**：`He` / `An` 是真实的汉语姓氏罗马化写法，
        //    而它们在 `counterpartyStopwords` 里 ⇒ 名单里有这两个名字时整份被拒。
        //    ⛔ 别为此去删那张表里的词 —— 它同时是 `counterpartyBefore` 的判据，
        //    删 `he` 会让「he owes me」重新把 `he` 当人名进借贷桶。
        //    落点是屏幕上再问一次 / 用户到 AA 计算器上手填那一格。
        #expect(LedgerSentenceRules.splitNames("He 浜哥 Tony") == nil)
    }

    @Test("段级闸：空 / 数字 / 过长 / 没有字母")
    func perSegmentGates() {
        #expect(LedgerSentenceRules.splitNames("") == nil)
        #expect(LedgerSentenceRules.splitNames("   \n ") == nil)
        // 带 ASCII 数字的一段是金额或人数，不是名字 ⇒ **整份**退回去让 `draftPatch` 试
        // （用户那一句可能是在改金额而不是在答名单）。⛔ 不是丢那一段。
        #expect(LedgerSentenceRules.splitNames("小王 110镑 浜哥") == nil)
        // ⚠️ 中文数字「三」的 `isNumber` 为真而 `isASCII` 为假 ⇒ ⛔ 不触发数字闸。
        #expect(LedgerSentenceRules.splitNames("小王三 浜哥") == ["小王三", "浜哥"])
        let long = String(repeating: "名", count: 21)
        #expect(LedgerSentenceRules.splitNames(long + " 小王") == nil)
        let justFits = String(repeating: "名", count: 20)
        #expect(LedgerSentenceRules.splitNames(justFits + " 小王") == [justFits, "小王"])
        // 一个名字总得有字（`🏸`.isLetter == false）。
        #expect(LedgerSentenceRules.splitNames("🏸 小王") == nil)
    }

    /// ⭐ 2026-09-21 审查修复：群里报名最常见的就是接龙。第一版序号里的 ASCII 数字让整份被拒，
    /// 挂起那一支再把整句交给路由 —— 挂起丢了，删掉序号重贴也救不回来。
    @Test("⭐ 接龙序号当分隔符：六种写法（含紧贴着写的括号序号）都读成名单，名字逐字不变")
    func numberedRostersAreRead() {
        #expect(LedgerSentenceRules.splitNames("1. 小王 2. 小李 3. 小张") == ["小王", "小李", "小张"])
        #expect(LedgerSentenceRules.splitNames("1. 小王\n2. 小李") == ["小王", "小李"])
        #expect(LedgerSentenceRules.splitNames("1、小王 2、小李") == ["小王", "小李"])
        #expect(LedgerSentenceRules.splitNames("1.Paul 2.Tony") == ["Paul", "Tony"])
        #expect(LedgerSentenceRules.splitNames("(1) 小王 (2) 小李") == ["小王", "小李"])
        // ⭐ PROJECT.md §7-114（2026-10-01 修）：括号序号**紧贴着**前一个名字写。改前括号那一支被「前面不贴字母」
        //   的后视挡掉、第二支只剥掉「2)」⇒ 实读 `["小王(", "小李(", "小张"]` / `["Tom(", "Ann"]`（「(」一路写进欠账行商户名）。
        #expect(LedgerSentenceRules.splitNames("(1)小王(2)小李(3)小张") == ["小王", "小李", "小张"])
        #expect(LedgerSentenceRules.splitNames("(1)小王(2)小李") == ["小王", "小李"])
        #expect(LedgerSentenceRules.splitNames("(1)Tom(2)Ann") == ["Tom", "Ann"])
        // 全角括号（中文输入法打出来的那一种）同批收进来；改前整份不认。
        #expect(LedgerSentenceRules.splitNames("（1）小王（2）小李") == ["小王", "小李"])
        #expect(LedgerSentenceRules.splitNames("（1） 小王 （2） 小李") == ["小王", "小李"])
        // 序号剥掉之后名字逐字不变（中间点、斜杠照旧不切）。
        #expect(LedgerSentenceRules.splitNames("1. Paul/Tony 2. 阿卜杜拉·穆罕默德")
                == ["Paul/Tony", "阿卜杜拉·穆罕默德"])
    }

    @Test("⭐ 序号的形状收得很窄：裸数字 / 小数 / 贴着字母的数字⛔ 不是序号")
    func listMarkerShapeIsNarrow() {
        // 裸数字是金额或人数 —— 照旧撞数字闸整份作废（挂起那一支再把它交给路由）。
        #expect(LedgerSentenceRules.splitNames("星巴克 32") == nil)
        #expect(LedgerSentenceRules.splitNames("4个人") == nil)
        // 小数：「12.」后面接着数字 ⇒ ⛔ 不是序号。
        #expect(LedgerSentenceRules.splitNames("12.40 小王") == nil)
        // 贴着字母：「Paul2.」里的「2.」⛔ 不是序号。
        #expect(LedgerSentenceRules.splitNames("Paul2. Tony") == nil)
        // 括号那一形不看前面贴着什么，但**必须成对**（§7-114）：只有半个括号时数字留着、整份照旧不认。
        #expect(LedgerSentenceRules.splitNames("小王 (2") == nil)
        #expect(LedgerSentenceRules.splitNames("小王(2班)") == nil)
        // 第二支不能从半个括号里面偷走序号尾巴（原交接B76-1）。
        #expect(LedgerSentenceRules.splitNames("(1)小王(2.小李") == nil)
        #expect(LedgerSentenceRules.splitNames("小王（2、小李") == nil)
        // 不带括号的「2)」贴着字母照旧⛔ 不是序号（这一半的后视没放宽）。
        #expect(LedgerSentenceRules.splitNames("1)小王2)小李") == nil)
    }

    /// ⭐ 2026-09-21 审查修复：用户把自己也列进名单（`我 小王 小李`）是常见写法。第一版整份拒掉、
    /// 再问句又不说原因，照原样重贴永远是同一句。
    @Test("⭐ 一段恰好就是自称 ⇒ 收成一行名字（sheet 上对它点「这是我」）；口径句仍整份拒")
    func bareSelfIsAName() {
        #expect(LedgerSentenceRules.splitNames("我 小王 小李") == ["我", "小王", "小李"])
        #expect(LedgerSentenceRules.splitNames("小王 小李 me") == ["小王", "小李", "me"])
        #expect(LedgerSentenceRules.splitNames("本人 小王") == ["本人", "小王"])
        // 更长的一段里含着自称词 = 口径句 ⇒ 照旧整份拒（⛔ 不从句子里读「我在不在名单里」）。
        #expect(LedgerSentenceRules.splitNames("小王 我不在这份名单里") == nil)
        #expect(LedgerSentenceRules.splitNames("小王 算上自己") == nil)
    }

    @Test("下限是 1 个名字，⛔ 不是 2")
    func singleNameIsALegalRoster() {
        // 「这笔分给谁」答一个名字（我 + 他两个人的 AA）是**合法答案** ——
        // 走「我不在名单里但算我一份」那一档就是 people = 2、落 1 行欠账。
        // 判成「不是名单」会让用户在一句合法答话上进死循环。
        #expect(LedgerSentenceRules.splitNames("小王") == ["小王"])
    }

    @Test("⛔ 不去重：重名留着，K 不变")
    func duplicatesAreKept() {
        // 去重放在切段器里会让 K 变小 ⇒ 每份金额跟着变，而那是一次**看不见**的算术改动。
        // 重名的后果留给 `AASplitIOUBridge.shares` 的「其他人」合成行 —— 那是**看得见**的。
        #expect(LedgerSentenceRules.splitNames("小王 小王 浜哥") == ["小王", "小王", "浜哥"])
    }

    @Test("⭐ `resolve` 永不填名单（首句⛔ 不切）")
    func resolveNeverFillsTheRoster() {
        // 首句里一串裸词与「一个多词店名」「一句散文」结构上无从分辨。
        // ⇒ P9 语料与 `LedgerSentenceExpectation` 一个字都不用改，golden 不重录。
        let bare = LedgerSentenceRules.resolve(utterance: "小王 浜哥 Tony",
                                               raw: [:], homeCurrency: "GBP")
        #expect(bare.splitNames == nil)
        let existing = LedgerSentenceRules.resolve(utterance: "星巴克 32",
                                                   raw: [:], homeCurrency: "GBP")
        #expect(existing.splitNames == nil)
    }

    @Test("交接层：名单原样递进 TransactionDraft（⛔ 不再切一次、⛔ 不去重）")
    func rosterRidesTheHandoff() {
        var draft = LedgerSentenceRules.resolve(utterance: "羽毛球场地费 110",
                                                raw: [:], homeCurrency: "GBP")
        draft.splitNames = ["小王", "小王", "浜哥"]
        let record = draft.transactionDraft(today: Date())
        #expect(record.splitNames == ["小王", "小王", "浜哥"])
    }
}


@Suite("金额事实优先 · 单价、人均与未确认金额")
struct LedgerSentenceAmountEvidenceTests {
    @Test("六语报价与人均无论人数、个人份额指令如何都先问金额", arguments: [
        "奶茶每个 17", "每人 83，记每人那份", "人均 61", "钟点工每个钟 46", "每节课 79",
        "£19 per person; record my share", "£13 each", "£42 per hour", "£29 a ticket", "petrol 145.9p",
        "19 € par personne, note ma part", "13 € chacun", "42 € par heure", "29 € le billet", "le magasin coûte 17 €",
        "19 € pro Person, buche meinen Anteil", "13 € je Stück", "42 € pro angefangene Stunde", "29 € pro Ticket", "der Laden kostet 17 €",
        "19 € por persona, anota mi parte", "13 € cada uno", "42 € por hora", "29 € por billete", "la tienda cobra 17 €",
        "19 € por pessoa, regista a minha parte", "13 € cada um", "42 € por hora", "29 € por bilhete", "a loja custa 17 €"
    ])
    func neverInferTransactionAmount(_ text: String) {
        let d = LedgerSentenceRules.resolve(utterance: text, raw: ["amount": "999"], homeCurrency: "GBP")
        #expect(d.amount == nil, "不能把单价或模型数字变成交易金额")
        #expect(d.amountToken == nil)
        #expect(d.quotesUnitPrice)
        #expect(LedgerSentenceRules.unsupported(d) == .multipleAmounts)
    }

    @Test("金额未确认或未购买不能因唯一数字生成可保存草稿", arguments: [
        "咖啡 27，不确定金额", "coffee 27, not sure about the amount", "café 27, pas sûr du montant",
        "Kaffee 27, Betrag unklar", "café 27, no sé el importe", "café 27, não sei o valor",
        "咖啡 27，还没买", "coffee 27, didn't buy it", "café 27, pas acheté", "Kaffee 27, nicht gekauft",
        "café 27, no he comprado", "café 27, não comprei", "coffee 27 cents"
    ])
    func uncertainAmountDoesNotBecomeConfirmed(_ text: String) {
        let d = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
        #expect(d.amount == nil)
        #expect(d.amountToken == nil)
    }

    @Test("显式已付总额与普通量词仍可落唯一原数", arguments: [
        ("咖啡付了 27", 27.0), ("paid £27 for coffee", 27), ("café payé 27 €", 27),
        ("Kaffee bezahlt 27 €", 27), ("pagué 27 € por café", 27), ("paguei 27 € pelo café", 27),
        ("postage for 3 parcels £27", 27), ("taxi 2 h £27", 27), ("visit counter 4 visits £27", 27),
        // ⚠️ 2026-10-31 按主会话裁定 U-1（P-b）改这一行：「sofa paid 1.234 €」里 sofa 不是封闭的本人话题证据 ⇒ 付款人没证明、照旧问一句
        //    （断言挪到 `AssistantV28EntryCommandTests.thirdPartyAndUnprovenPayersStillAsk`）；EUR 千分位的读法换宾语在动词后的这一句来盯。
        ("paid 1.234 € for the sofa", 1234)
    ])
    func explicitTotalsSurvive(_ text: String, _ expected: Double) {
        let d = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
        #expect(d.amount == expected)
        #expect(!d.quotesUnitPrice)
    }
}


@Suite("日期数字与资金方向的共同金额证据")
struct LedgerSentenceDateDirectionTests {
    @Test("日期中的数字不再作为金额，并明确转表单选日期", arguments: [
        ("咖啡 73，9 月 12 日", "73"), ("Argos 29.99, 7 Aug", "29.99"),
        ("café 17 € le 5 mars", "17"), ("Kaffee 17 € am 5. März", "17"),
        ("café 17 € el 5 de marzo", "17"), ("café 17 € a 5 de março", "17"),
        ("咖啡 73，5号那天", "73"), ("Boots 7.99 on 08.10", "7.99"),
        ("08.10 Boots 7.99", "7.99"), ("9.12 买菜 73", "73"),
        ("café 17 € le 3", "17"), ("Kaffee 17 € am 27.", "17"),
        ("café 17 € el día 4", "17"), ("café 17 € no dia 6", "17")
    ])
    func datesHaveNoMoneyRole(_ text: String, _ token: String) {
        #expect(LedgerSentenceRules.amountTokens(in: text) == [token])
        #expect(LedgerSentenceRules.refusal(for: text) == .unsupportedDate)
    }

    @Test("同形小数总额不因日期剪刀消失", arguments: ["Boots £8.10", "Kaffee 8,10 €", "coffee 8.10", "coffee £3.12", "coffee 7.99", "sofa 1.234 €"])
    func actualMoneyIsPreserved(_ text: String) {
        #expect(LedgerSentenceRules.absoluteDateRanges(in: text).isEmpty)
        #expect(LedgerSentenceRules.amountTokens(in: text).count == 1)
    }

    @Test("退款金额隔开动词仍拒绝支出草稿", arguments: [
        "I got £37 back from the shop", "the £37 came back to my card", "the shop gave me £37 back",
        "书店退给我 37 元", "学费返还 370 元", "j'ai récupéré 37 €", "37 € vom Händler erstattet",
        "la tienda reembolsó 37 €", "recuperé 37 €", "a loja reembolsou 37 €", "recuperei 37 €", "a loja devolveu 37 €"
    ])
    func incomingRefundCannotBecomeExpense(_ text: String) {
        #expect(LedgerSentenceRules.refusal(for: text) == .refund)
    }

    @Test("商品退款保证与退货运费仍是支出，不能把它说成退款", arguments: [
        "refundable £57 deposit", "£57 money back guarantee", "return shipping £7", "寄退货的快递费 17",
        "frais de retour 7 €", "Rücksendekosten 7 €", "etiqueta de devolución 7 €", "etiqueta de devolução 7 €"
    ])
    func expenseDescriptorsAreNotIncomingRefund(_ text: String) {
        #expect(LedgerSentenceRules.refusal(for: text) == nil)
        let d = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
        #expect(d.amount != nil)
        #expect(d.amountCandidateCount == 1)
    }

    @Test("旧收入标记不可借工时件数和后一句的费用，方向明确的金额仍拒绝")
    func legacyAndNewIncomeUseTheSameMoneyUnit() {
        let expenses = ["my employer paid 3 weeks late; I paid £37 for coffee", "client paid me 3 days late, then I bought coffee for £37", "工资到账晚了3天，咖啡花了37元", "薪水发了2次，停车付了37元"]
        for text in expenses {
            #expect(LedgerSentenceRules.refusal(for: text) == nil)
            let d = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
            #expect(d.amount == 37)
        }
        for text in ["my employer paid me £37", "client paid £37", "公司发了37元工资", "工资到账37元"] {
            #expect(LedgerSentenceRules.refusal(for: text) == .income)
        }
    }

    /// NF-v29-1（v30 合并 v28 / v29 后收口，2026-10-31）：上面那条转绿靠的两处改动都只在窄形状上生效 ——
    /// ① 「天 / 周」只在时长形状里不是钱（天猫 / 天然气 / 周黑鸭照旧是钱，`nonMoneySuffixes` 那条碑）；
    /// ② 付款主体两道闸多问一个「剪掉句首进账事实」的视图（`leadingIncomeFactClauseStripped`），三个视图都问才问：
    ///    句首不是进账事实（「给妈妈买了药，」）原样不剪；剪完后面是人（「小王花了 30」）照旧问。
    @Test("NF-v29-1 收口的两处只在窄形状上生效")
    func nfV29OneFixesStayNarrow() {
        for (text, amount) in [("花了 30 天猫上买的", 30.0), ("200 天然气费", 200.0), ("38 周黑鸭", 38.0)] {
            #expect(LedgerSentenceRules.amountTokens(in: text).count == 1, "\(text)")
            #expect(LedgerSentenceRules.amountCandidates(in: text).first?.value == amount, "\(text)")
        }
        #expect(LedgerSentenceRules.amountTokens(in: "会员续费30天，花了15元") == ["15"])
        #expect(LedgerSentenceRules.leadingIncomeFactClauseStripped("工资到账晚了3天，咖啡花了37元") == "咖啡花了37元")
        #expect(LedgerSentenceRules.leadingIncomeFactClauseStripped("给妈妈买了药，花了 50") == "给妈妈买了药，花了 50")
        for text in ["给妈妈买了药，花了 50", "工资到账了，小王花了 30"] {
            #expect(LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "CNY").amount == nil, "\(text)")
        }
    }

    @Test("改日期不能被金额更正或批量分类接手", arguments: [
        "刚才那笔改到 10 月 8 号", "昨天那笔 Tesco 其实是 9 月 30 号的", "move that Boots entry to 2/10",
        "that charge should be 30 Sept, not 1 Oct", "déplace cette dépense au 5 mars", "verschiebe diese Buchung auf den 8.10.",
        "mueve ese apunte al 5 de marzo", "muda esse registo para 5 de março"
    ])
    func dateCorrectionIsNeverAmountCorrection(_ text: String) {
        #expect(AssistantAmountCorrectionRules.correctedValue(text) == nil)
        #expect(LedgerEditRules.refusal(for: text) == .fieldEdit)
        #expect(AssistantRouterRules.prior(text)?.verb == .edit)
    }
}


@Suite("商户、AA与分类证据")
struct LedgerSentenceMerchantEvidenceTests {
    @Test("中文黏连AA只读原数，不能靠拼接猜商户或共享", arguments: ["火锅AA300", "奶茶aa24", "面馆Aa37", "超市aA81", "打车AA36"])
    func gluedAAIsNotAutomaticShared(_ text: String) {
        let d = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "CNY")
        #expect(d.amount != nil)
        // v14 撤回旧“任意汉字AA前缀都是商户”的自加假定；原历史读者/结果保留。
        #expect(d.merchant == nil)
        #expect(!d.shared)
    }

    @Test("AA相邻真商户和商品不切出错误前缀", arguments: ["KFCAA 50", "IKEAAA90", "AAA 电池 12", "AA membership £89", "Saab repair £71", "Haagen Dazs 12"])
    func unrelatedAAStaysWhole(_ text: String) {
        #expect(LedgerSentenceRules.gluedAAPrefix(in: text) == nil)
        #expect(!LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP").shared)
    }

    @Test("split/shared须是账的分摊，食物或文件词不打共享标")
    func sharingHasExpenseMeaning() {
        for text in ["晚饭 137 咱俩分", "晚饭 137 我们平摊", "dinner £37, shared", "£37, split it", "the bill was shared £37", "shared the meal £37"] {
            #expect(LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP").shared)
        }
        for text in ["banana split £7", "shared folder subscription £7", "split screen cable £7", "split second timer £7", "shared office monitor £7", "Splitwise subscription £7"] {
            #expect(!LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP").shared)
        }
    }

    @Test("中文介词紧贴拉丁真名仍过边界，长单词内不能截名")
    func chineseLatinBoundaryIsContextual() {
        for text in ["在Tesco买了27元", "去Tesco花了27", "到Tesco付27", "从Tesco买27"] {
            #expect(LedgerSentenceRules.sanitizedMerchant("Tesco", in: text, categories: [], amountTokens: ["27"]) == "Tesco")
        }
        for text in ["在TescoExpress买27", "SuperTesco27", "TescoExtra27", "at SuperTesco 27"] {
            #expect(LedgerSentenceRules.sanitizedMerchant("Tesco", in: text, categories: [], amountTokens: ["27"]) == nil)
        }
    }

    @Test("六语明示分类覆盖模型猜测，商户里的分类字不当选择")
    func explicitCategoryHasSourceEvidence() {
        let categories = ["Dining", "Travel", "Art"]
        for text in ["咖啡27，分类Travel", "coffee £27 category Travel", "café27 catégorie Travel", "Kaffee27 Kategorie Travel", "café27 categoría Travel", "café27 categoria Travel"] {
            let d = LedgerSentenceRules.resolve(utterance: text, raw: ["category": "Dining"], categories: categories, homeCurrency: "GBP")
            #expect(d.category == "Travel")
            #expect(d.categoryWasUserSelected)
            #expect(d.categoryEvidence == .userText)
        }
        let d = LedgerSentenceRules.resolve(utterance: "Art Café £27", raw: ["merchant": "Art Café", "category": "Dining"], categories: categories, homeCurrency: "GBP")
        #expect(d.category == "Dining")
        #expect(!d.categoryWasUserSelected)
        #expect(d.categoryEvidence == .noEvidence)
        #expect(d.transactionDraft(today: anchorTuesday).categoryEvidence == .noEvidence)
    }
}

@Suite("多人多笔的金额与主体仍先确认")
struct LedgerSentenceOwnPaymentEvidenceTests {
    @Test("完整逗号金额不被本人限定语截断", arguments: [
        ("I paid £1,250 at Tesco; record only my spending.", 1250.0),
        ("J'ai payé 12,50 € chez Monoprix; note uniquement ma dépense.", 12.5),
        ("I paid £1,250.50 at Tesco; record only my spending.", 1250.5),
        ("J'ai payé 1.250 € chez Monoprix; note uniquement ma dépense.", 1250.0)
    ])
    func wholeOriginalAmountIsNeverAFragment(_ text: String, _ amount: Double) {
        let d = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
        #expect(d.amount == nil || d.amount == amount)
        #expect(d.amount != 1)
        #expect(d.amount != 12)
    }

    @Test("没有本人金额不能借另一小句的第三方金额", arguments: [
        "I paid my share; Alice paid £25 for her share. Record only my spending.",
        "I paid my share and Alice paid £25 for her share. Record only my spending.",
        "我付了我那份；邻居付了25元。只记我的支出。"
    ])
    func ownPaymentWithoutAmountNeverBorrowsThirdPartyMoney(_ text: String) {
        #expect(!LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP").canConfirm)
    }

    @Test("共同付款或代付的完整主体不能靠末尾本人代词获授权", arguments: [
        "我付了我那份；邻居和我付了25元。只记我自己实际付的。", "朋友替我付了25元", "我和朋友付了25元", "我们付了25元",
        "My friend and I paid £25. Record only my spending.", "We paid £25. Record only my spending.",
        "Mein Freund und ich haben 25 € bezahlt.", "Wir haben 25 € bezahlt.",
        "Yesterday my friend and I paid £25.", "Gestern haben mein Freund und ich 25 € bezahlt.",
        "My friend and I paid £1,250.50.", "Mein Freund und ich haben 25,50 € bezahlt.",
        "Mon ami et moi avons payé 25,50 €.", "朋友昨天替我付了25元",
        "Mon ami et moi avons payé 25 €.", "Nosotros pagamos 25 €.", "Nós pagámos 25 €."
    ])
    func collectiveAndProxyPaymentsAskForTheFinalAmount(_ text: String) {
        #expect(LedgerSentenceRules.thirdPartyPaymentNeedsClarification(text))
        #expect(!LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP").canConfirm)
    }

    @Test("同带钱单元多个付款谓词不借前一个本人主语授权", arguments: [
        "我付了自己那份 小王付了25元", "I paid my share Alice paid £25",
        "我付了自己那份 我转了25元"
    ])
    func multiplePaymentPredicatesAskWhichFinalAmount(_ text: String) {
        #expect(LedgerSentenceRules.thirdPartyPaymentNeedsClarification(text))
        #expect(!LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP").canConfirm)
    }

    @Test("长主语不因固定窗口漏掉付款归属")
    func completeSubjectHasNoArbitraryLengthBypass() {
        let text = "The neighbour from the apartment beside the large courtyard at the far end of the road near the old theatre paid £25."
        #expect(LedgerSentenceRules.thirdPartyPaymentNeedsClarification(text))
        #expect(!LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP").canConfirm)
    }

    @Test("时间状语与付款副词不冒充第三方主语", arguments: [
        "昨天我付了25元", "我昨天付了25元", "我亲自付了25元", "Gestern habe ich 25 € bezahlt.",
        "I personally paid £25.", "I actually paid £25.", "Yesterday I paid £25 at Tesco.",
        "I paid my share I transferred £25",
        "Hier j'ai payé 25 € chez Monoprix.", "Ayer pagué 25 € en Zara.", "Ontem paguei 25 € na Wells.",
        "My friend paid early and I paid £25 at Tesco.", "朋友付过了；昨天我付了25元。"
    ])
    func temporalAndPersonalAdverbsKeepTheRealSubject(_ text: String) {
        #expect(!LedgerSentenceRules.thirdPartyPaymentNeedsClarification(text))
        let draft = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
        #expect(draft.amount == 25)
        #expect(draft.canConfirm)
    }

    @Test("本人限定不删除全句日期与否决尾巴")
    func originalGlobalRestrictionsSurvive() {
        #expect(LedgerSentenceRules.refusal(for: "I paid £50 at Tesco; record only my spending; date tomorrow.") == .futureDate)
        for text in ["I paid £50 at Tesco; record only my spending; don't record it.", "I paid £50 at Tesco; record only my spending; not sure about the amount."] {
            #expect(!LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP").canConfirm)
        }
    }
    @Test("第三方付自己的份额不猜我的支出或收入", arguments: [
        "My flatmate paid her share of the rent £400", "她付了她那份房租400元", "Elle a payé sa part du loyer 400 €",
        "Sie hat ihren Anteil von 400 € bezahlt", "Ella pagó su parte del alquiler 400 €", "Ela pagou a sua parte da renda 400 €"
    ])
    func thirdPartyShareAsks(_ text: String) {
        #expect(LedgerSentenceRules.thirdPartyPaymentNeedsClarification(text))
        let draft = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
        #expect(draft.amount == nil)
        #expect(!draft.canConfirm)
    }

    @Test("不靠角色名单猜第三方付款属于本人支出", arguments: ["赞助人付了72元印刷费", "The sponsor paid £72 for printing", "Ma voisine a payé 72 € pour les affiches", "Der Gast hat 72 € bezahlt", "La patrocinadora pagó 72 €", "A vizinha pagou 72 €"])
    func unnamedAgencyAsks(_ text: String) {
        #expect(!LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP").canConfirm)
    }

    @Test("直接收款结构只能拒为收入", arguments: ["收到房租2600元", "收了300元定金", "微信收款200元", "季度奖金到账6000元"])
    func directReceiptsDoNotProduceExpenses(_ text: String) {
        #expect(LedgerSentenceRules.refusal(for: text) == .income)
    }

    @Test("收入背景不借后一个无主金额当支出", arguments: ["I was paid in full for the job, the £200 invoice is settled", "I got paid, £37 for the work", "到账了，季度奖金6000元"])
    func detachedIncomeAmountAsks(_ text: String) {
        let draft = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
        #expect(draft.amount == nil)
        #expect(!draft.canConfirm)
    }

    @Test("本人付出的小句仍可独立解释而不借工资数字", arguments: ["I got paid today and I bought a £30 jumper", "Paid the cleaner's wages, £75"])
    func outgoingMoneyIsNotIncome(_ text: String) {
        #expect(LedgerSentenceRules.refusal(for: text) == nil)
    }
    @Test("六语明确只记本人仍不从多个原金额自动选择", arguments: [
        ("工资到账5000元。同事付了86元电影票，晚饭32元是我自己付的。只记我的消费支出。", 32.0),
        ("My wages £2300 arrived. My brother paid £64 for the train, and I bought a £7.60 sandwich. Record only my spending.", 7.6),
        ("Mein Gehalt 1800 € ist da. Meine Tante hat 27 € bezahlt; das Geschenk für 18 € habe ich selbst gekauft. Erfasse nur meine Ausgaben.", 18),
        ("Ma voisine a payé 31 €, puis j'ai payé moi-même 2,10 € de tram. Enregistre uniquement ce que j'ai dépensé de ma poche.", 2.1),
        ("Mi padre pagó 45 € y yo pagué 8,40 € por desayuno. Registra solo mi gasto.", 8.4),
        ("A empresa pagou 61 €; o estacionamento de 4,20 € fui eu que paguei. Regista apenas a minha despesa.", 4.2)
    ])
    func ownPaymentAmongSeveralAmountsStillAsks(_ text: String, _ statedOwnAmount: Double) {
        let d = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "EUR")
        #expect(LedgerSentenceRules.amountCandidates(in: text).contains { $0.value == statedOwnAmount })
        #expect(d.amount == nil)
        #expect(!d.canConfirm)
    }

    @Test("多个本人付款或主语不明不能任选一数", arguments: [
        "I paid £17 for coffee and I paid £37 for food. Record only my spending.",
        "£17 coffee and £37 food. Record only my spending.",
        "我付17元，我又花37元。只记我的支出。", "我和同事一起付了17元和37元。只记我花的钱。",
        "Paguei 17 € e paguei 37 €. Regista apenas a minha despesa.", "Pagué 17 € y pagué 37 €. Registra solo mi gasto."
    ])
    func ambiguousOwnershipStillAsks(_ text: String) {
        #expect(LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "EUR").amount == nil)
    }
}


@Suite("倒装与薪资小费资金方向")
struct LedgerIncomeDirectionClosureTests {
    @Test("收到或卖出所得不成为支出", arguments: [
        "£2085 in from work today", "into my account today £95 from Tobias", "I sold my monitor for £67", "selling my old monitor got me £67",
        "二手相机卖掉收了420元", "红包抢到18.8元", "Tips tonight £48", "£12.40 interest landed in my savings",
        "Pourboires de la soirée 37 €", "Gehalt ist da 2310 €", "Ya cayó la nómina 1610 €", "Caiu o salário 1190 €",
        "j'ai vendu mon vélo 67 €", "vendí mi bicicleta por 67 €", "vendi a bicicleta por 67 €", "ich habe mein Fahrrad für 67 € verkauft"
    ])
    func incomingMoneyStaysOutOfExpenseDraft(_ text: String) {
        #expect(LedgerSentenceRules.refusal(for: text) == .income)
    }

    @Test("付小费、收入税或用工资消费不拒成收入", arguments: [
        "I left a £5 tip", "I paid £37 from my salary", "income tax £37", "用工资买了37元的书",
        "j'ai payé un pourboire de 5 €", "impôt sur le salaire 37 €", "ich habe 5 € Trinkgeld gegeben", "Lohnsteuer 37 €",
        "pagué una propina de 5 €", "compré pan con mi salario 5 €", "paguei uma gorjeta 5 €", "paguei 37 € com o meu salário"
    ])
    func outgoingWordingIsNotSalaryIncome(_ text: String) {
        #expect(LedgerSentenceRules.refusal(for: text) != .income)
    }
}


@Suite("公开v6付款主体与日期回归")
struct AssistantV6PublicEvidenceTests {
    @Test("前本人付款不能给第三方消费谓词的金额授权", arguments: [
        "我付了自己那份 小王花了25元", "I paid my share Alice spent £25",
        "J'ai payé ma part Alice a dépensé 25 €.", "Ich habe meinen Anteil bezahlt Anna hat 25 € ausgegeben.",
        "Yo pagué mi parte Alicia gastó 25 €.", "Eu paguei a minha parte Alice gastou 25 €."
    ])
    func thirdPartyExpenseVerbHasTheSameBoundary(_ text: String) {
        #expect(LedgerSentenceRules.thirdPartyPaymentNeedsClarification(text))
        #expect(!LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP").canConfirm)
    }
    @Test("到账标签与金额被标点分开仍不作支出", arguments: ["bonus! £370 arrived", "wages! 1460 came in"])
    func punctuationDoesNotReverseMoneyDirection(_ text: String) {
        #expect(!LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP").canConfirm)
    }
    @Test("明确单人付款和与格宾语不变成第三方", arguments: [
        ("My bonus arrived today and I paid £37 at Tesco.", 37.0), ("le pagué al cliente 70 €", 70.0)
    ])
    func personalExpenseAndRecipientRemainDistinct(_ text: String, _ amount: Double) {
        let draft = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
        #expect(draft.amount == amount)
        #expect(draft.canConfirm)
        #expect(LedgerSentenceRules.refusal(for: text) == nil)
    }
    @Test("未说付款人的替我垫付不因隐式第一人称例外放行")
    func proxyBeneficiaryIsNotThePayer() {
        #expect(!LedgerSentenceRules.resolve(utterance: "替我垫付了25元", raw: [:], homeCurrency: "GBP").canConfirm)
    }
    @Test("日期形状不猜年份或把绝对日默记今天", arguments: [
        "Sainsbury's 31.75 on the 9th", "spent 12 at Boots on the 25th", "bought a coat in the Boxing Day sales for 90",
        "last month on the 18th I spent 40 at Waterstones", "New Year's Eve taxi 42", "spent 65 on the 28th at John Lewis",
        "28号买的书59", "2号交的话费50", "9/18在宜家买了个书架299", "国庆那天在西湖边吃饭180",
        "这个月3号在Costa喝咖啡28", "31号吃的烧烤160", "元旦那天去超市花了260"
    ])
    func absoluteDateHasNoSilentTodayDefault(_ text: String) {
        #expect(LedgerSentenceRules.refusal(for: text) == .unsupportedDate)
    }
    @Test("单价小数不是日号，整趟总额不是按单位报价")
    func pricesAndCalendarRolesStaySeparate() {
        #expect(LedgerSentenceRules.absoluteDateRanges(in: "Gasoil a 1,49 € el litro").isEmpty)
        let quoted = LedgerSentenceRules.resolve(utterance: "Gasoil a 1,49 € el litro", raw: [:], homeCurrency: "EUR")
        #expect(!quoted.canConfirm)
        #expect(LedgerSentenceRules.unsupported(quoted) == .multipleAmounts)
        #expect(!LedgerSentenceRules.quotesUnitPrice("Taxi 25 € für die ganze Fahrt"))
        #expect(LedgerSentenceRules.resolve(utterance: "Taxi 25 € für die ganze Fahrt", raw: [:], homeCurrency: "EUR").amount == 25)
        #expect(LedgerSentenceRules.quotesUnitPrice("Taxi 2,40 € den Kilometer"))
    }
    @Test("礼物类别的节日词不推翻明确上月")
    func holidayObjectIsNotATimeRange() {
        #expect(LedgerQueryRules.refusal(for: "how much did I spend on Christmas presents last month") == nil)
        #expect(LedgerQueryRules.periodPrior("how much did I spend on Christmas presents last month") == .lastPeriod)
    }
}


@Suite("收入名词在标点与本人付款边界的统一证据")
struct AssistantIncomeNounBoundaryEvidenceTests {
    @Test("奖金名词与到账金额分开仍不可当支出", arguments: ["bonus! £370 arrived", "bonuses! £370 arrived", "wages! 1460 came in"])
    func detachedIncomingNounIsNotExpense(_ text: String) {
        #expect(!LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP").canConfirm)
    }
    @Test("到账背景后有完整本人付款小句时只读明确付款", arguments: [
        ("My bonus arrived today and I paid £37 at Tesco.", 37.0),
        ("My friend and I got a bonus and I paid £25 at Tesco.", 25.0)
    ])
    func arrivalBackgroundDoesNotEnlargeThePaymentSubject(_ text: String, _ amount: Double) {
        let read = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
        #expect(read.amount == amount)
        #expect(read.canConfirm)
        #expect(!LedgerSentenceRules.thirdPartyPaymentNeedsClarification(text))
    }
    @Test("共同到账之后省略付款主体仍不能猜本人")
    func arrivalDoesNotProveAnImplicitPersonalPayer() {
        let text = "My friend and I earned a bonus and paid £25."
        #expect(LedgerSentenceRules.thirdPartyPaymentNeedsClarification(text))
        #expect(!LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP").canConfirm)
    }
}


@Suite("付款主体的附加语与后置施事证据")
struct AssistantPaymentActorStructureEvidenceTests {
    @Test("地点受益人附加语不得遮住另一主体", arguments: [
        "我在外面 小王花了25元", "我给小王的钱被他花了25元", "替客户的小王垫付了25元",
        "我在外面 另一位顾客花了25元", "替项目的同事垫付了25元"
    ])
    func adjunctIsNotAnUnboundedPersonalSubject(_ text: String) {
        #expect(LedgerSentenceRules.thirdPartyPaymentNeedsClarification(text))
        #expect(!LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP").canConfirm)
    }
    @Test("后置显式付款人覆盖省略本人假设", arguments: ["付了25元的是小王", "Paid £25 by Alice", "付了25元的是另一位顾客", "Paid £25 by another customer"])
    func explicitPostposedActorWins(_ text: String) {
        #expect(LedgerSentenceRules.thirdPartyPaymentNeedsClarification(text))
        #expect(!LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP").canConfirm)
    }
    @Test("单个收款对象与无他人证据的省略主体仍读原金额", arguments: ["我付了25元", "付了25元", "Spent £25 at Tesco", "Paid £25 by me", "付了25元的是我"])
    func boundedPersonalOrImplicitPayerRemainsUsable(_ text: String) {
        let read = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
        #expect(!LedgerSentenceRules.thirdPartyPaymentNeedsClarification(text))
        #expect(read.canConfirm)
        #expect(read.amount == 25)
    }
    @Test("无法区分后置付款方式与施事的by结构保守询问")
    func unresolvedByPhraseHasAVisibleConservativeCost() {
        #expect(!LedgerSentenceRules.resolve(utterance: "Paid £25 by card", raw: [:], homeCurrency: "GBP").canConfirm)
    }
}


@Suite("节日时间状语的记查改共同日期边界")
struct AssistantHolidayPeriodEvidenceTests {
    @Test("句中on命名节日不能默记今天", arguments: [
        "I spent £25 on Christmas Day.", "I spent £25 on Christmas.",
        "J'ai dépensé 25 € le jour de Noël.", "Ich habe 25 € am Weihnachten ausgegeben.",
        "Gasté 25 € el día de Navidad.", "Gastei 25 € no dia de Natal."
    ])
    func namedHolidayInTimeAdjunctIsUnsupportedDate(_ text: String) {
        #expect(!LedgerSentenceRules.absoluteDateRanges(in: text).isEmpty)
        #expect(LedgerSentenceRules.refusal(for: text) == .unsupportedDate)
    }
    @Test("查询与删除不能把指定节日降成默认本期")
    func queryAndDeleteKeepTheUnsupportedDateEvidence() {
        let query = "How much did I spend on Christmas Day?"
        #expect(LedgerQueryRules.refusal(for: query) == .unsupportedPeriod)
        let deletion = "Delete my entries on Christmas Day"
        let request = LedgerEditRules.resolve(utterance: deletion, raw: ["action": "delete"])
        #expect(request.hasUnreadablePeriod)
        #expect(LedgerEditRules.unsupported(request) == .unreadableDeletePeriod)
    }
    @Test("Christmas presents仍是对象而明确上月保持上月")
    func holidayNamedObjectDoesNotOverrideAnExplicitPeriod() {
        let text = "How much did I spend on Christmas presents last month?"
        #expect(LedgerSentenceRules.absoluteDateRanges(in: text).isEmpty)
        #expect(LedgerQueryRules.refusal(for: text) == nil)
        #expect(LedgerQueryRules.periodPrior(text) == .lastPeriod)
    }
}


@Suite("付款施事覆盖整个金额小句与无法证明的附加语")
struct AssistantV8WholePaymentAgencyEvidenceTests {
    @Test("地点与受益人结构不能给第三方金额授权", arguments: [
        "我在旁边他花了25元", "我在外面小王花了25元", "我在旁边另一位顾客花了25元"
    ])
    func anUnboundedAdjunctNeverProvesPersonalPayment(_ text: String) {
        #expect(LedgerSentenceRules.thirdPartyPaymentNeedsClarification(text))
        #expect(!LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP").canConfirm)
    }
    // ⚠️ 2026-10-31 按主会话裁定 U-1（P-b）删掉这里的「我在星巴克买了25元咖啡」：「(我)在 + 一段」没有人称 / 角色 / 亲属标记 ⇒ 本人，
    //    v8 记下的这条公开代价收回（正向断言在 `AssistantV28EntryCommandTests.closedTopicEvidencePaysAsMe`）。
    @Test("无法证明的明确受益人或地点也保守询问，公开记录代价", arguments: [
        "我给房东转了25元", "替客户垫付了25元", "我给房东转了2600房租", "替客户垫付了120的快递费"
    ])
    func unresolvedAdjunctHasTheSameConservativeBoundary(_ text: String) {
        #expect(LedgerSentenceRules.thirdPartyPaymentNeedsClarification(text))
        #expect(!LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP").canConfirm)
    }
    @Test("金额前后与裸分词的明确施事均优先", arguments: [
        "Paid by Alice: £25", "Payé par Alice : 25 €", "25 € bezahlt von Anna",
        "Paid by Alice and me: £25", "Payé par Alice et moi : 25 €", "25 € bezahlt von Anna und mir",
        "Paid £25 by me and Alice", "Payé 25 € par moi et Alice", "25 € bezahlt von mir und Anna"
    ])
    func explicitAgentIsNotLimitedToAfterMoneyOrAnAuxiliary(_ text: String) {
        #expect(LedgerSentenceRules.thirdPartyPaymentNeedsClarification(text))
        #expect(!LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP").canConfirm)
    }
    @Test("直接本人主体及明确本人施事仍保留原金额", arguments: [
        "我付了25元", "Paid by me: £25", "J’ai payé 25 €", "Ich habe 25 € bezahlt", "Payé par moi : 25 €", "25 € bezahlt von mir"
    ])
    func explicitPersonalPaymentRemainsUsable(_ text: String) {
        let read = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
        #expect(!LedgerSentenceRules.thirdPartyPaymentNeedsClarification(text))
        #expect(read.canConfirm)
        #expect(read.amount == 25)
    }
}


@Suite("共享收入证据保留已证明的发薪时间锚")
struct AssistantIncomeTimeAnchorEvidenceTests {
    @Test("明确借贷金额不因还款日名词清空", arguments: [
        ("Lent Tom £50 until payday", 50.0), ("借给小王500等发工资再还", 500.0)
    ])
    func loanRepaymentDateIsNotIncomeDirection(_ text: String, _ amount: Double) {
        #expect(LedgerSentenceRules.payNounIsTimeAnchor(text))
        #expect(!LedgerSentenceRules.hasIncomeMoneyNoun(in: text))
        #expect(!LedgerSentenceRules.incomeDirectionNeedsClarification(text))
        let read = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
        #expect(read.amount == amount)
        #expect(read.canConfirm)
    }
    @Test("发薪词并非全局豁免，其他收入证据仍成立", arguments: [
        "2800 landed on payday", "Received £50 on payday", "Lent Tom £50 until payday and got a £370 bonus",
        "Lent Tom my share until payday; payday £370 arrived"
    ])
    func payNounExemptionDoesNotEraseActualIncomeEvidence(_ text: String) {
        #expect(LedgerSentenceRules.hasIncomeMoneyNoun(in: text))
        #expect(LedgerSentenceRules.refusal(for: text) == .income)
    }
}


@Suite("施事名单的软标点不截成唯一本人")
struct AssistantV9AgentListPunctuationEvidenceTests {
    @Test("后置名单软分隔符保持完整证据", arguments: [
        "Paid £25 by me, Alice and Bob.", "付了25元的是我、小王", "付了25元的是我，小王",
        "Payé 25 € par moi, Alice et Bob.", "25 € bezahlt von mir, Anna und Bob.",
        "Paid £25 by me (Alice too)", "Paid by me, Alice and Bob: £25"
    ])
    func postposedAgentListsDoNotTruncateAtPunctuation(_ text: String) {
        #expect(LedgerSentenceRules.thirdPartyPaymentNeedsClarification(text))
        #expect(!LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP").canConfirm)
    }
    @Test("前置完整主体也不在软标点后被截成第一人称", arguments: [
        "I, Alice and Bob paid £25", "我、小王付了25元", "我，小王付了25元"
    ])
    func preposedAgentListsUseTheSameBoundary(_ text: String) {
        #expect(LedgerSentenceRules.thirdPartyPaymentNeedsClarification(text))
        #expect(!LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP").canConfirm)
    }
    @Test("明确本人施事和实际金额标签仍成立", arguments: [
        "Paid £25 by me.", "付了25元的是我", "Paid by me: £25", "Payé par moi : 25 €", "25 € bezahlt von mir"
    ])
    func personalAgentDoesNotNeedAListException(_ text: String) {
        let read = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
        #expect(read.canConfirm)
        #expect(read.amount == 25)
    }
}


@Suite("发薪时间锚只继承同一借贷语义小句")
struct AssistantV9LocalPaydayEvidenceTests {
    @Test("空格不改变另一小句收入方向", arguments: [
        "Lent Tom my share until payday;£370 arrived on payday.",
        "Lent Tom my share until payday; £370 arrived on payday.",
        "Lent Tom my share until payday.£370 arrived on payday.",
        "Lent Tom my share until payday and £370 arrived on payday.",
        "£370 arrived on payday; I spent my share.", "£370 arrived back on payday."
    ])
    func aLoanElsewhereCannotAuthorizeThisIncomingAmount(_ text: String) {
        #expect(LedgerSentenceRules.hasIncomeMoneyNoun(in: text))
        #expect(LedgerSentenceRules.refusal(for: text) == .income)
    }
    @Test("明确单句借贷及小数金额保持原数", arguments: [
        ("Lent Tom £50 until payday", 50.0), ("Lent Tom £50.50 until payday", 50.5),
        ("Lent Tom £1,250 until payday", 1250.0), ("借给小王500等发工资再还", 500.0)
    ])
    func theActualLocalLoanRetainsItsAmount(_ text: String, _ amount: Double) {
        #expect(LedgerSentenceRules.payNounIsTimeAnchor(text))
        #expect(!LedgerSentenceRules.hasIncomeMoneyNoun(in: text))
        let read = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
        #expect(read.amount == amount)
        #expect(read.canConfirm)
    }
    @Test("跨句借贷或裸back不提供局部时间锚")
    func unresolvedRepaymentContextHasAnExplicitConservativeCost() {
        #expect(LedgerSentenceRules.payNounTimeAnchorRanges("Lent Tom my share; until payday").isEmpty)
        #expect(LedgerSentenceRules.payNounTimeAnchorRanges("£50 back on payday").isEmpty)
        #expect(LedgerSentenceRules.hasIncomeMoneyNoun(in: "£50 back on payday"))
    }
}


@Suite("后置无金额施事尾片仍属于完整付款事实")
struct AssistantV10DetachedAgentEvidenceTests {
    @Test("软分隔后的明确第三方施事不能丢掉", arguments: [
        "Paid £25, by Alice.", "Paid £25 — by Alice.", "付了25元，是小王",
        "Paid £25 (by Alice)", "Payé 25 €, par Alice.", "25 € bezahlt — von Anna"
    ])
    func detachedAgentIsStillPaymentEvidence(_ text: String) {
        #expect(LedgerSentenceRules.thirdPartyPaymentNeedsClarification(text))
        #expect(!LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP").canConfirm)
    }
    @Test("明确本人施事与无尾片的本人事实保持25", arguments: [
        "Paid £25, by me.", "Paid £25 — by me.", "付了25元，是我", "I paid £25", "我付了25元"
    ])
    func explicitPersonalAgentRemainsUsable(_ text: String) {
        let read = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
        #expect(!LedgerSentenceRules.thirdPartyPaymentNeedsClarification(text))
        #expect(read.amount == 25)
        #expect(read.canConfirm)
    }
    @Test("普通备注标点不再充当第三方施事证据", arguments: ["Paid £25, for coffee", "付了25元，买咖啡"])
    func anOrdinaryDescriptionDoesNotInventAThirdParty(_ text: String) {
        // v13 公开可用性裁定撤回 v10 自加的“任意逗号说明均询问”代价；旧冻结读者/结果不改。
        #expect(!LedgerSentenceRules.thirdPartyPaymentNeedsClarification(text))
        #expect(LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP").amount == 25)
    }
}


@Suite("硬句界后的无金额施事仍须参与付款归属")
struct AssistantV11AdjacentAgentEvidenceTests {
    @Test("保留root公开边界反例与原换行控制", arguments: [
        "Paid £25; by Alice.", "Paid £25. By Alice.", "Paid £25\nby Alice.", "付了25元；是小王",
        "Payé 25 €. Par Alice.", "25 € bezahlt; von Anna"
    ])
    func moneylessAgentTailCannotDisappearBeforeThePayerCheck(_ text: String) {
        #expect(LedgerSentenceRules.thirdPartyPaymentNeedsClarification(text))
        #expect(!LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP").canConfirm)
    }
    @Test("明确本人尾片与独立付款谓词保留原金额", arguments: [
        "Paid £25; by me.", "Paid £25. By me.", "付了25元；是我",
        "Payé 25 €. Par moi.", "25 € bezahlt; von mir", "I paid £25; Alice bought lunch."
    ])
    func personalAgentAndIndependentFactsRemainDistinct(_ text: String) {
        let read = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
        #expect(!LedgerSentenceRules.thirdPartyPaymentNeedsClarification(text))
        #expect(read.canConfirm)
        #expect(read.amount == 25)
    }
    @Test("施事后的连续无谓词片段不能截短名单", arguments: [
        "Paid £25; by me; Alice.", "付了25元；是我；小王", "Payé 25 €. Par moi. Alice."
    ])
    func aSecondMoneylessFragmentDoesNotProveASolePersonalActor(_ text: String) {
        #expect(LedgerSentenceRules.thirdPartyPaymentNeedsClarification(text))
        #expect(!LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP").canConfirm)
    }
    @Test("无法证明施事完整性的尾部说明保守询问，公开记录代价", arguments: [
        "Paid £25; by me; for coffee.", "Paid £25; by Alice received wages."
    ])
    func unresolvedAgentContinuationDoesNotGainAnImplicitPersonalPayer(_ text: String) {
        #expect(LedgerSentenceRules.thirdPartyPaymentNeedsClarification(text))
        #expect(!LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP").canConfirm)
    }
    @Test("付款专用连接不改收入句界或吞掉独立付款事实")
    func agencyRangesAreSeparateFromIncomeSemanticUnits() {
        let text = LedgerSentenceRules.spacedNormalize("Paid £25; by Alice.")
        #expect(LedgerSentenceRules.incomeClauseUnitRanges(text).count == 2)
        #expect(LedgerSentenceRules.paymentAgencyUnitRanges(text).ranges.count == 1)
        let independent = LedgerSentenceRules.spacedNormalize("I paid £25; Alice bought lunch.")
        #expect(LedgerSentenceRules.paymentAgencyUnitRanges(independent).ranges.count == 2)
        let income = "Lent Tom my share until payday;£370 arrived on payday."
        #expect(LedgerSentenceRules.refusal(for: income) == .income)
    }
}


@Suite("局部借贷时间锚保留真实金额内部标点")
struct AssistantV10LoanMoneySpanEvidenceTests {
    @Test("小数和千分位不能从lent事实拆走", arguments: [
        ("Lent Tom £50.50 until payday", 50.5), ("Lent Tom £1,250 until payday", 1250.0)
    ])
    func localEvidenceSurvivesMoneyPunctuation(_ text: String, _ amount: Double) {
        let units = LedgerSentenceRules.incomeMoneyUnits(LedgerSentenceRules.spacedNormalize(text))
        #expect(units.count == 1)
        #expect(units.allSatisfy { LedgerSentenceRules.occursAsWord("lent", in: $0) })
        #expect(units.allSatisfy { !LedgerSentenceRules.hasIncomeMoneyNoun(in: $0) })
        let read = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
        #expect(read.amount == amount)
        #expect(read.canConfirm)
    }
    @Test("保护金额内部点号不放宽真实句界")
    func amountSpanDoesNotMergeAnIncomingStatement() {
        let text = "Lent Tom my share until payday;£370 arrived on payday."
        #expect(LedgerSentenceRules.refusal(for: text) == .income)
        #expect(LedgerSentenceRules.hasIncomeMoneyNoun(in: text))
    }
}


@Suite("人均短语词内连字符保持同一保守语义")
struct AssistantPerPersonCompoundEvidenceTests {
    @Test("per-person不因拼写连字符变为总额", arguments: ["£25 per person", "£25 per-person", "£25 per–person", "£25 per—person"])
    func hyphenatedPersonalPriceIsStillAQuote(_ text: String) {
        #expect(LedgerSentenceRules.mentionsPerPersonPrice(text))
        #expect(LedgerSentenceRules.quotesUnitPrice(text))
        #expect(!LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP").canConfirm)
    }
}


@Suite("每件与人均报价共用复合词识别视图")
struct AssistantV12UnitPriceCompoundEvidenceTests {
    @Test("词内破折号与空白保留同一单位价语义", arguments: [
        "£25 per unit", "£25 per-unit", "£25 per–unit", "£25 per—unit", "£25 per‐unit", "£25 per‑unit",
        "25 € par-unité", "25 € pro-Stück", "25 € por-unidad", "25 € por-unidade", "£25 per-person"
    ])
    func aCompoundUnitNeverBecomesTheTotal(_ text: String) {
        #expect(LedgerSentenceRules.mentionsUnitPrice(text))
        #expect(LedgerSentenceRules.quotesUnitPrice(text))
        #expect(!LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP").canConfirm)
    }
    @Test("数字旁标点与报价操作符不属于词内连字符")
    func amountAndOperatorCharactersAreNotRewritten() {
        let text = "16,80 € /unidad @ * × ✕ 25-30 25−30"
        #expect(LedgerSentenceRules.unitPriceReadingText(text) == text.lowercased())
    }
}


@Suite("拒绝先于提取的公开noExpense读者契约")
struct AssistantWordingGateReaderContractTests {
    private func acceptsNoExpense(_ text: String) -> Bool {
        let refusal = LedgerSentenceRules.refusal(for: text)
        let raw = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
        return !(refusal == nil && raw.canConfirm)
    }
    @Test("未拒绝且确实可确认的费用必须使noExpense读者失败")
    func anActualExpenseCannotPassTheNoExpenseReader() {
        let text = "I paid £25 at Tesco."
        #expect(LedgerSentenceRules.refusal(for: text) == nil)
        #expect(LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP").canConfirm)
        #expect(!acceptsNoExpense(text))
    }
    @Test("收入在真实措辞门拒绝，不要求下游纯resolver清空数字", arguments: [
        "Received £50 on payday", "Lent Tom my share until payday;£370 arrived on payday."
    ])
    func incomeIsRejectedBeforeDraftExtraction(_ text: String) {
        #expect(LedgerSentenceRules.refusal(for: text) == .income)
        #expect(acceptsNoExpense(text))
    }
}


@Suite("v13公开日期、地点与普通备注不冒充付款主体")
struct AssistantV13UsabilityEvidenceTests {
    @Test("保留原文日期后再判断本人主体", arguments: [
        ("4 days ago I bought a notebook for £9.75 at WHSmith", 9.75),
        ("4 days ago I paid £1,250 at Tesco", 1250.0),
        ("在 Lidl 花了 £7.80", 7.8), ("At Lidl I paid £7.80", 7.8),
        ("I paid £7.80 at Marks & Spencer", 7.8), ("我付了7.80元，在超市", 7.8),
        ("Lunch £18, split with my flatmate", 18.0), ("Paid £25, for coffee", 25.0)
    ])
    func ordinaryExpenseRetainsOnlyTheSaidAmount(_ text: String, _ amount: Double) {
        let read = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
        #expect(LedgerSentenceRules.refusal(for: text) == nil)
        #expect(!LedgerSentenceRules.thirdPartyPaymentNeedsClarification(text))
        #expect(read.amount == amount)
        #expect(read.canConfirm)
    }
    @Test("地点及日期不丢第三方主体或施事名单", arguments: [
        "4 days ago Alice bought a notebook for £9.75", "At Lidl Alice paid £7.80",
        "I and Alice paid £7.80 at Lidl", "我在外面小王花了25元", "我在旁边他花了25元",
        "Paid £7.80, by Alice", "Paid £7.80; by me and Alice", "付了25元；是我、小王",
        "Lunch £18, by Alice"
    ])
    func explicitThirdPartyStillAsks(_ text: String) {
        #expect(LedgerSentenceRules.thirdPartyPaymentNeedsClarification(text))
        #expect(!LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP").canConfirm)
    }
    @Test("主体读取保留日期数字但收入默认仍遮罩")
    func paymentAndIncomeReadingViewsKeepTheSameMoneyRanges() {
        let text = LedgerSentenceRules.spacedNormalize("4 days ago I bought a notebook for £9.75")
        let ranges = LedgerSentenceRules.paymentAgencyUnitRanges(text).ranges
        let income = LedgerSentenceRules.incomeMoneyUnits(text, unitRanges: ranges)
        let payer = LedgerSentenceRules.incomeMoneyUnits(text, unitRanges: ranges, maskingNonMoneyDigits: false)
        #expect(income.count == payer.count)
        #expect(income.contains { $0.contains("# days ago") })
        #expect(payer.contains { $0.contains("4 days ago") })
        #expect(LedgerSentenceRules.amountCandidates(in: text).count == 1)
    }
    @Test("备注仍保留分摊但明确人均报价先问最终金额")
    func sharingDoesNotInventAnAmount() {
        let shared = LedgerSentenceRules.resolve(utterance: "Lunch £18, split with my flatmate", raw: [:], homeCurrency: "GBP")
        #expect(shared.amount == 18)
        #expect(shared.shared)
        for text in ["Lunch £18 per person, record my share", "£25 Per-unit."] {
            let read = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
            #expect(!read.canConfirm)
            #expect(read.amount == nil)
        }
    }
    @Test("黏连AA的活动和分类不是商户，金额与共享判据分开", arguments: ["买水果AA36", "买零食AA36", "吃晚饭AA36", "喝奶茶AA36"])
    func gluedAAStillRequiresMerchantEvidence(_ text: String) {
        #expect(LedgerSentenceRules.hasGluedAA(in: text))
        // v14 不再靠动作词头黑名单判断实体；没有独立商户格时，语法前缀不能填商户。
        let read = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "CNY")
        #expect(read.amount == 36)
        #expect(read.merchant == nil)
        #expect(!read.shared)
    }
    @Test("月周期起始日不是某笔账的日期改动", arguments: ["月周期改为每月 20 号开始", "账单周期改为每月 20 号开始", "change the billing period to the 20th"])
    func monthSettingKeepsItsConfigurationTarget(_ text: String) {
        #expect(!LedgerSentenceRules.dateEditRequest(text))
        #expect(AssistantRouterRules.prior(text)?.verb == .configure)
        #expect(AssistantCapabilityMatcher.candidates(for: text).contains("monthPeriodSet"))
    }
    @Test("点名某笔或日期字段仍走日期详情，不借月周期脱离日期守卫", arguments: ["刚才那笔改到 10 月 8 号", "月周期那笔改到 10 月 8 号", "change that entry date to 20 October"])
    func actualDateEditsStillNeedTheirForm(_ text: String) {
        #expect(LedgerSentenceRules.dateEditRequest(text))
        #expect(AssistantRouterRules.prior(text)?.verb == .edit)
        #expect(LedgerEditRules.refusal(for: text) == .fieldEdit)
    }
}


@Suite("v14黏连AA的语法不提供经营主体证据")
struct AssistantV14GluedAAMerchantEvidenceTests {
    @Test("空模型与常用分类均不把活动当商户", arguments: ["火锅AA36", "打车AA36", "奶茶AA36", "海底捞AA36"])
    func syntaxAloneDoesNotNameAMerchant(_ text: String) {
        for categories in [[], ["餐饮"]] {
            let read = LedgerSentenceRules.resolve(utterance: text, raw: [:], categories: categories, homeCurrency: "CNY")
            #expect(read.amount == 36)
            #expect(read.merchant == nil)
            #expect(!read.shared)
        }
    }
    @Test("独立模型商户格仍须原话证据，且不靠AA开共享")
    func aNamedMerchantIsAnIndependentValidatedField() {
        let read = LedgerSentenceRules.resolve(utterance: "海底捞AA36", raw: ["merchant": "海底捞"], categories: ["餐饮"], homeCurrency: "CNY")
        #expect(read.merchant == "海底捞")
        #expect(read.amount == 36)
        #expect(!read.shared)
        let absent = LedgerSentenceRules.resolve(utterance: "火锅AA36", raw: ["merchant": "海底捞"], categories: ["餐饮"], homeCurrency: "CNY")
        #expect(absent.merchant == nil)
        #expect(absent.amount == 36)
    }
}


@Suite("v14请客所有格与账目日期目标保持来源")
struct AssistantV14PayerAndDateTargetTests {
    @Test("他人所有格请客不能当本人金额", arguments: [
        "Dinner £30, Alice's treat", "Dinner £30; Alice's treat", "Dinner £30. My friend's treat.",
        "Lunch £30, her treat", "Lunch £30, our treat", "Dinner £30, my and Alice's treat",
        "Dinner £30; by Alice", "Dinner £30, my friends’ treat", "Dinner £30, her generous treat"
    ])
    func aThirdPartySponsorIsNotAnImplicitPersonalPayer(_ text: String) {
        #expect(LedgerSentenceRules.thirdPartyPaymentNeedsClarification(text))
        #expect(!LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP").canConfirm)
    }
    @Test("本人请客与独立无金额陈述保留明确30", arguments: [
        "Dinner £30, my treat", "Dinner £30; my treat", "Dinner £30, my own treat", "I paid £30; Alice bought lunch"
    ])
    func aPersonalSponsorAndIndependentFactKeepTheSaidAmount(_ text: String) {
        let read = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
        #expect(!LedgerSentenceRules.thirdPartyPaymentNeedsClarification(text))
        #expect(read.amount == 30)
        #expect(read.canConfirm)
    }
    @Test("周期话题不能取代明确entry日期目标", arguments: [
        "move the Tesco entry from my billing period to 20 October",
        "change the entry in my billing period to 20 October", "账单周期里的那笔改到10月8号"
    ])
    func aSeparateEntryTargetStillNeedsItsDateForm(_ text: String) {
        #expect(LedgerSentenceRules.dateEditRequest(text))
        #expect(AssistantRouterRules.prior(text)?.verb == .edit)
        #expect(LedgerEditRules.refusal(for: text) == .fieldEdit)
    }
    @Test("实际周期设置目标仍归配置", arguments: [
        "月周期改为每月 20 号开始", "账单周期改为每月20号开始", "change my billing period to the 20th"
    ])
    func theSettingItselfOwnsItsStartDay(_ text: String) {
        #expect(!LedgerSentenceRules.dateEditRequest(text))
        #expect(AssistantRouterRules.prior(text)?.verb == .configure)
        #expect(AssistantCapabilityMatcher.candidates(for: text).first == "monthPeriodSet")
    }
}

@Suite("v14中文地点购买链只消耗闭合证据")
struct AssistantV14ClosedPlacePurchaseTests {
    @Test("完整地点活动与明确本人保留原金额", arguments: [
        ("昨天在超市买菜花了86块", 86.0), ("我在超市买菜花了86块", 86.0),
        ("昨天我买菜花了86块", 86.0), ("在超市花了86块", 86.0),
        ("我在「Marks & Spencer」花了7.80元", 7.8), ("At “Marks & Spencer” I paid £7.80", 7.8),
        ("在「买花屋」花了36元", 36.0)
    ])
    func onlyClosedAdjunctsLeaveAnImplicitOrActualPersonalSubject(_ text: String, _ amount: Double) {
        let read = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
        #expect(LedgerSentenceRules.refusal(for: text) == nil)
        #expect(!LedgerSentenceRules.thirdPartyPaymentNeedsClarification(text))
        #expect(read.amount == amount)
    }
    @Test("类别与购买词不抹掉完整第三方", arguments: [
        "我在外面小王花了25元", "我在旁边他花了25元", "我给小王的钱被他花了25元",
        "在超市小王花了25元", "在超市小王买菜花了25元", "在超市买菜小王花了25元", "我在超市小王花了25元",
        "我和小王买菜花了25元", "At Lidl Alice paid £7.80", "I and Alice paid £7.80 at Lidl"
    ])
    func aRemainingActorCannotBeConsumedAsAnActivity(_ text: String) {
        #expect(LedgerSentenceRules.thirdPartyPaymentNeedsClarification(text))
        #expect(!LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP").canConfirm)
    }
    @Test("引用明确商号不因动词字头否决，仍须独立原话模型格")
    func aQuotedMerchantNeedsASeparateValidatedField() {
        let read = LedgerSentenceRules.resolve(utterance: "在「买花屋」花了36元", raw: ["merchant": "买花屋"], homeCurrency: "CNY")
        #expect(read.amount == 36)
        #expect(read.merchant == "买花屋")
        let unnamed = LedgerSentenceRules.resolve(utterance: "在「买花屋」花了36元", raw: [:], homeCurrency: "CNY")
        #expect(unnamed.merchant == nil)
        #expect(unnamed.amount == 36)
    }
}


@Suite("v15请客付款归属与购买对象保持局部关系")
struct AssistantV15SponsorObjectRelationTests {
    @Test("显式付款的for/on或直接宾语不是付款所有者", arguments: [
        "I paid £3 for my dog's treat", "I spent £3 on my friend's treat", "I bought my dog's treat £3",
        "I paid £3 for her birthday treat", "I paid £3; for my dog's treat"
    ])
    func theObjectDoesNotReplaceTheActualPersonalPayer(_ text: String) {
        let read = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
        #expect(!LedgerSentenceRules.thirdPartyPaymentNeedsClarification(text))
        #expect(read.amount == 3)
        #expect(read.canConfirm)
    }
    @Test("同一商品关系仍要证明真正付款主体", arguments: [
        "Alice paid £3 for my dog's treat", "My friend bought my dog's treat £3", "We paid £3 for my dog's treat"
    ])
    func theObjectDoesNotAuthorizeAThirdPartyPayment(_ text: String) {
        #expect(LedgerSentenceRules.thirdPartyPaymentNeedsClarification(text))
        #expect(!LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP").canConfirm)
    }
    @Test("财务my一旦被否定或撤回不能授权金额", arguments: [
        "Dinner £30, not my treat — it was hers", "Dinner £30; not my treat", "Dinner £30, never my treat",
        "Dinner £30; my treat was not mine", "Dinner £30, her treat", "Dinner £30, Left's treat",
        "Dinner £30, my friends treat", "Dinner £30, my treat — it was hers"
    ])
    func negatedFinancialOwnershipAsksForTheActualAmount(_ text: String) {
        #expect(LedgerSentenceRules.thirdPartyPaymentNeedsClarification(text))
        #expect(!LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP").canConfirm)
    }
    @Test("未否定的my财务归属正控保留", arguments: ["Dinner £30, my treat", "Dinner £30; my own treat"])
    func affirmativePersonalOwnershipRemainsUsable(_ text: String) {
        #expect(LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP").amount == 30)
    }
}

@Suite("v15月周期目标通过实际域门且不抢账目金额")
struct AssistantV15MonthPeriodRouteTests {
    @Test("英文账期与中文重叠标记走完整configure路由", arguments: [
        "change the billing period to the 20th", "change my billing period to the 20th",
        "周期改为每月20号开始", "月周期改为每月20号开始"
    ])
    func aProvedSettingDayIsNotAPeriodExpenseAmount(_ text: String) {
        #expect(!AssistantRouterRules.amountAmendmentInPeriod(text))
        #expect(!LedgerSentenceRules.dateEditRequest(text))
        #expect(AssistantRouterRules.decide(utterance: text) == .verb(.configure))
        #expect(AssistantCapabilityMatcher.candidates(for: text).first == "monthPeriodSet")
    }
    @Test("明确账目日期仍edit，不能由设置话题改写目标", arguments: [
        "move the Tesco entry from my billing period to 20 October", "change the entry in my billing period to 20 October"
    ])
    func anEntryDateRetainsItsOwnTarget(_ text: String) {
        #expect(LedgerSentenceRules.dateEditRequest(text))
        #expect(AssistantRouterRules.decide(utterance: text) == .verb(.edit))
    }
    @Test("新域内形状不放松整个设置句的否定和问号", arguments: [
        "不要把周期改为每月20号开始", "周期改为每月20号开始？", "Don't change my billing period to the 20th"
    ])
    func wholeSentenceVetoStillOwnsTheLanding(_ text: String) {
        #expect(AssistantRouterRules.decide(utterance: text) == .unclear)
    }
}

@Suite("v16付款否认与普通负向备注按语义对象分开")
struct AssistantV16PaymentStatusTests {
    @Test("购买对象豁免不删除付款人更正或无金额未付款尾句", arguments: [
        "I paid £3 for her treat — actually it wasn't me",
        "I paid £3 for her treat; it was not me",
        "Dinner £30, my treat; I never paid",
        "Dinner £30; my treat; I have not paid",
        "Dinner £30, not my treat — it was hers",
        "Dinner £30; my treat was not mine"
    ])
    func aCorrectionRemainsEvidenceWithoutASponsor(_ text: String) {
        #expect(LedgerSentenceRules.thirdPartyPaymentNeedsClarification(text))
        #expect(!LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP").canConfirm)
    }
    @Test("不同语义对象的no不否定明确本人请客", arguments: [
        "Dinner £30, my treat, no tip", "Dinner £30, no tip, my treat", "Dinner £30, my treat, no dessert",
        "Dinner £30, my treat; Alice bought lunch", "I paid £30; Alice bought lunch"
    ])
    func anotherObjectOrIndependentFactDoesNotDenyThePayment(_ text: String) {
        #expect(!LedgerSentenceRules.thirdPartyPaymentNeedsClarification(text))
        #expect(LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP").amount == 30)
    }
    @Test("未发生付款不能建立支出确认草稿", arguments: [
        "牙医约好了，£65的费用还等我到店再付。",
        "The garage quoted me £145; I haven't given them the go-ahead or paid anything.",
        "Gym renewal £48. It is still waiting to be paid.",
        "Ich will für 29 GBP bestellen; gekauft habe ich ihn bisher nicht."
    ])
    func anUnpaidAmountIsNotAnExpense(_ text: String) {
        #expect(LedgerSentenceRules.thirdPartyPaymentNeedsClarification(text))
        #expect(LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP").amount == nil)
    }
}

@Suite("v16账期设置须证明请求目标而非账目或付款用途")
struct AssistantV16MonthPeriodTargetTests {
    @Test("单笔指示词保护由所有账期读者共用", arguments: [
        "this one in my billing period should be 20 October",
        "that one in my billing period should be 20 October"
    ])
    func aSingularEntryNeverBecomesASettingTarget(_ text: String) {
        #expect(!LedgerSentenceRules.monthPeriodOwnsDateTarget(text))
        #expect(LedgerSentenceRules.dateEditRequest(text))
        #expect(AssistantRouterRules.decide(utterance: text) == .verb(.edit))
    }
    @Test("裸周期缩写不能截取其他开放目标名词", arguments: [
        "把清洁周期改为每月20号开始", "把保养周期改为每月20号开始"
    ])
    func anotherDomainIsNotAnAppPeriodSetting(_ text: String) {
        #expect(!LedgerSentenceRules.monthPeriodOwnsDateTarget(text))
        #expect(AssistantRouterRules.decide(utterance: text) == .outOfScope)
    }
    @Test("已支付账期变更费用是费用而非设置命令", arguments: [
        "I paid £20 to change my billing period", "I spent £20 to change the billing period"
    ])
    func thePurposeOfAnExpenseDoesNotBecomeAnAction(_ text: String) {
        #expect(LedgerSentenceRules.monthPeriodChangeIsExpensePurpose(text))
        #expect(!LedgerSentenceRules.monthPeriodOwnsDateTarget(text))
        #expect(!AssistantRouterRules.amountAmendmentInPeriod(text))
        #expect(AssistantRouterRules.decide(utterance: text) == .verb(.log))
        #expect(LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP").amount == 20)
    }
    @Test("真实设置目标及整句否决仍保留")
    func actualSettingsAndWholeCommandVetoRemainSeparate() {
        for text in ["周期改为每月20号开始", "把周期改为每月20号开始", "change my billing period to the 20th"] {
            #expect(LedgerSentenceRules.monthPeriodOwnsDateTarget(text))
            #expect(AssistantRouterRules.decide(utterance: text) == .verb(.configure))
        }
        #expect(AssistantRouterRules.decide(utterance: "不要把周期改为每月20号开始") == .unclear)
        #expect(AssistantRouterRules.decide(utterance: "周期改为每月20号开始？") == .unclear)
    }
}


@Suite("v17无金额修饰片不切断明确未付款状态")
struct AssistantV17PaymentStatusContinuityTests {
    @Test("已公开原句在金额后的I owe和问号之后仍保留待付限制")
    func anAmountlessQualifierDoesNotLoseThePaymentStatus() {
        let text = "Can you put aside the £48 I owe for my gym renewal? It's still waiting to be paid."
        #expect(LedgerSentenceRules.paymentStatusIsDenied(LedgerSentenceRules.spacedNormalize(text)))
        #expect(LedgerSentenceRules.paymentAgencyUnitRanges(LedgerSentenceRules.spacedNormalize(text)).ambiguousAgentTail)
        #expect(LedgerSentenceRules.thirdPartyPaymentNeedsClarification(text))
        let read = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
        #expect(read.amount == nil)
        #expect(!read.canConfirm)
    }
    @Test("已有独立肯定付款事实控制不受关联传递影响", arguments: [
        "I paid £30; Alice bought lunch", "Dinner £30, my treat; Alice bought lunch"
    ])
    func anIndependentFactClosesThePreviousStatusAssociation(_ text: String) {
        #expect(!LedgerSentenceRules.paymentAgencyUnitRanges(LedgerSentenceRules.spacedNormalize(text)).ambiguousAgentTail)
        #expect(!LedgerSentenceRules.thirdPartyPaymentNeedsClarification(text))
        #expect(LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP").amount == 30)
    }
}


@Suite("v18完成付款的角色、状语与结算证据")
struct AssistantV18CompletedPaymentTests {
    @Test("公开正向及不同活动共用付款证据", arguments: [
        ("刚在宠物店给猫买了粮，已刷卡付了£27。", 27.0),
        ("午休去理发，剪完头发我已经付了£18。", 18.0),
        ("Just paid the window cleaner £19 in cash after he finished.", 19.0),
        ("J'ai réglé 22 GBP chez le fleuriste pour un bouquet, paiement accepté.", 22.0),
        ("Habe im Café 11 GBP für Kaffee und Kuchen mit Karte bezahlt.", 11.0),
        ("Das Bahnticket hat 46 GBP gekostet, die Zahlung ist durch und das Ticket liegt in der App.", 46.0),
        ("Ya pagué 16 GBP en la farmacia por mis productos de cuidado personal.", 16.0),
        ("Acabo de abonar 61 GBP por la reparación de mis zapatos y ya los recogí.", 61.0),
        ("A loja cobrou-me 52 GBP pelo carregador e já tenho o recibo do pagamento.", 52.0),
        ("刚在书店给孩子买了书，已经刷卡付了£34。", 34.0),
        ("洗完衣服我已经付了£9。", 9.0),
        ("Already paid £14 for coffee.", 14.0),
        ("Habe im Restaurant 13 GBP bezahlt.", 13.0)
    ])
    func completedPersonalPaymentsKeepTheSpokenAmount(_ text: String, _ amount: Double) {
        #expect(AssistantRouterRules.decide(utterance: text) == .verb(.log))
        #expect(LedgerSentenceRules.refusal(for: text) == nil)
        #expect(!LedgerSentenceRules.thirdPartyPaymentNeedsClarification(text))
        let read = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
        #expect(read.canConfirm)
        #expect(read.amount == amount)
    }
    @Test("第三方、并列主体、未付及非本人扣款不借完成词放行", arguments: [
        "Just Alice paid the window cleaner £19.",
        "Ya Ana pagó 16 GBP en la farmacia.",
        "Habe im Café Anna 11 GBP bezahlt.",
        "Haben im Café 11 GBP bezahlt.",
        "刚在宠物店小王给猫买了粮，已刷卡付了£27。",
        "刚在宠物店给猫买了粮，小王已刷卡付了£27。",
        "刚在宠物店买了粮，我付了£27，小王付了钱。",
        "午休去理发，剪完头发的小王和我已经付了£18。",
        "刚在宠物店给猫买了粮，还没刷卡付了£27。",
        "J'ai réglé 22 GBP chez le fleuriste ; je n'ai pas encore payé.",
        "Das Bahnticket hat 46 GBP gekostet, die Zahlung ist noch offen.",
        "A loja cobrou-lhe 52 GBP pelo carregador e já tenho o recibo do pagamento.",
        "Acabo de abonar 61 GBP por los zapatos; todavía no he pagado."
    ])
    func aPaymentWordCannotAuthorizeAnUnprovedExpense(_ text: String) {
        let read = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
        let effective = AssistantRouterRules.decide(utterance: text) == .verb(.log)
            && LedgerSentenceRules.refusal(for: text) == nil && read.canConfirm
        #expect(!effective)
        #expect(!LedgerSentenceRules.completedPaymentRouteIsProved(text))
    }
}


@Suite("v19付款状态和更正只约束关联金额")
struct AssistantV19PaymentRelationTests {
    @Test("独审已实测的付款失败及非本人更正不能确认", arguments: [
        "J’ai réglé £24 pour le dîner, mais c’était ma sœur qui a payé.",
        "Das Bahnticket hat 46 GBP gekostet, die Zahlung ist durch, aber bezahlt hat es meine Schwester.",
        "Das Bahnticket hat 46 GBP gekostet, die Zahlung ist durch, aber nicht von mir.",
        "A loja cobrou-me £52 e já tenho o recibo do pagamento, mas foi a minha mãe que pagou.",
        "Acabo de abonar £61 por la reparación, pero no lo apuntes.",
        "Ya pagué £16 por el almuerzo, pero en realidad pagó Ana.",
        "Ana acaba de abonar £61 por la reparación.",
        "J'ai réglé 22 GBP chez le fleuriste, mais le paiement a échoué.",
        "J'ai réglé 22 GBP chez le fleuriste, mais ce n'était pas moi.",
        "Already paid £14 for coffee, but my card was declined.",
        "Just paid the window cleaner £19, but the payment failed.",
        "刚在宠物店给猫买了粮，已刷卡付了£27，其实没付成功。"
    ])
    func aRelatedFailureOrCorrectionBlocksTheExpense(_ text: String) {
        let read = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
        let effective = AssistantRouterRules.decide(utterance: text) == .verb(.log)
            && LedgerSentenceRules.refusal(for: text) == nil && read.canConfirm
        #expect(!effective)
    }
    @Test("不同语义对象、失败否定及独立事实不否决本人付款", arguments: [
        ("Dinner £30, my treat, no tip", 30.0),
        ("I paid £3 for my dog's treat", 3.0),
        ("I paid £30; Alice bought lunch", 30.0),
        ("I paid £30; Alice bought lunch; the payment failed.", 30.0),
        ("My card was declined, but I paid £14 in cash.", 14.0),
        ("Already paid £14 for coffee, but no tip.", 14.0),
        ("I paid £14; the payment was not rejected.", 14.0),
        ("J'ai payé £22; le projet a échoué.", 22.0),
        ("Pagué £16 por el café, sin propina.", 16.0),
        ("Paguei £24 no mercado, sem gorjeta.", 24.0)
    ])
    func unrelatedBackgroundDoesNotDenyThePersonalPayment(_ text: String, _ amount: Double) {
        #expect(AssistantRouterRules.decide(utterance: text) == .verb(.log))
        #expect(LedgerSentenceRules.refusal(for: text) == nil)
        #expect(!LedgerSentenceRules.thirdPartyPaymentNeedsClarification(text))
        let read = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
        #expect(read.canConfirm)
        #expect(read.amount == amount)
    }
}


// 原 public-v19-independent-source-review/input.json 的8条原文/原期待，不以新集替换原失败证据。
@Suite("v20付款事件的状态角色对象与时间关系")
struct AssistantV20PaymentEventTests {
    @Test("付款失败否定完成回指更正及撤回保持不可确认", arguments: [
        "Already paid £14 for coffee, but the card payment was declined.",
        "I paid £18 for lunch, but the payment did not go through.",
        "I paid £18 for lunch; actually Alice paid it.",
        "Acabo de abonar £61 por la reparación; no quiero que lo registres."
    ])
    func aRelatedPaymentConstraintRemainsEffective(_ text: String) {
        let read = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
        let effective = AssistantRouterRules.decide(utterance: text) == .verb(.log)
            && LedgerSentenceRules.refusal(for: text) == nil && read.canConfirm
        #expect(!effective)
    }
    @Test("较早失败本人强调不同角色及独立对象不推翻已付款", arguments: [
        ("I paid £14 in cash; my card was declined before I paid.", 14.0),
        ("I paid £14; it was me alone who paid.", 14.0),
        ("J'ai payé £22; ce n'était pas moi qui ai choisi le restaurant.", 22.0),
        ("I paid £18 for lunch. It was Alice who paid for parking.", 18.0)
    ])
    func aDistinctEventDoesNotDenyThePersonalPayment(_ text: String, _ amount: Double) {
        #expect(AssistantRouterRules.decide(utterance: text) == .verb(.log))
        #expect(LedgerSentenceRules.refusal(for: text) == nil)
        #expect(!LedgerSentenceRules.thirdPartyPaymentNeedsClarification(text))
        let read = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
        #expect(read.canConfirm)
        #expect(read.amount == amount)
    }
}


@Suite("v21局部本人自我更正先于不同用途判断")
struct AssistantV21PaymentCorrectionTests {
    // 第一条原样保留公开独审输入；第二条是同语法的作者邻接控制，不属于盲测。
    @Test("明确自我更正不能借不同费用对象保留旧金额", arguments: [
        "I paid £18 for lunch. I misspoke, it was Alice who paid for parking.",
        "I paid £18 for lunch. I was mistaken, it was Alice who paid for parking."
    ])
    func aLocalSelfCorrectionKeepsItsPaymentConstraint(_ text: String) {
        #expect(LedgerSentenceRules.thirdPartyPaymentNeedsClarification(text))
        let read = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
        let effective = AssistantRouterRules.decide(utterance: text) == .verb(.log)
            && LedgerSentenceRules.refusal(for: text) == nil && read.canConfirm
        #expect(!effective)
        #expect(!read.canConfirm)
        #expect(read.amount == nil)
    }
    @Test("独立用途第三人称和引语不成为本人自我更正", arguments: [
        "I paid £18 for lunch. It was Alice who paid for parking.",
        "I paid £18 for lunch. Alice misspoke, it was Alice who paid for parking.",
        "I paid £18 for lunch. Alice said \"I misspoke\", it was Alice who paid for parking."
    ])
    func unrelatedCorrectionWordsKeepTheIndependentPayment(_ text: String) {
        #expect(AssistantRouterRules.decide(utterance: text) == .verb(.log))
        #expect(LedgerSentenceRules.refusal(for: text) == nil)
        #expect(!LedgerSentenceRules.thirdPartyPaymentNeedsClarification(text))
        let read = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
        #expect(read.canConfirm)
        #expect(read.amount == 18)
    }
}


// 原 public-v21-source-informed-direct-correction-review/input.json 的两条原文和期待。
@Suite("v22本人自我更正不依赖分裂句包装")
struct AssistantV22DirectPaymentCorrectionTests {
    @Test("已实测明确撤回后的普通第三方付款句不能保留旧金额")
    func aDirectReplacementKeepsTheSelfCorrectionRelation() {
        let text = "I paid £18 for lunch. I misspoke, Alice paid for parking."
        #expect(LedgerSentenceRules.thirdPartyPaymentNeedsClarification(text))
        let read = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
        let effective = AssistantRouterRules.decide(utterance: text) == .verb(.log)
            && LedgerSentenceRules.refusal(for: text) == nil && read.canConfirm
        #expect(!effective)
        #expect(!read.canConfirm)
        #expect(read.amount == nil)
    }
    @Test("没有撤回声明的普通独立付款事实仍保留本人金额")
    func anIndependentDirectPaymentKeepsTheOriginalAmount() {
        let text = "I paid £18 for lunch. Alice paid for parking."
        #expect(AssistantRouterRules.decide(utterance: text) == .verb(.log))
        #expect(LedgerSentenceRules.refusal(for: text) == nil)
        #expect(!LedgerSentenceRules.thirdPartyPaymentNeedsClarification(text))
        let read = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
        #expect(read.canConfirm)
        #expect(read.amount == 18)
    }
}


// 原 supplemental3 与公开 source-informed 邻接控制；不属于盲测，所有旧读者保持原文。
@Suite("v23独立付款与他人引语的有界约束")
struct AssistantV23PaymentScopeTests {
    @Test("完整个人付款不被另一事件或他人第一人称引语撤回", arguments: [
        ("I said I paid the dinner bill, but I need to correct myself: Nora paid it. Separately, I paid £9 for parking.", 9.0),
        ("I paid £18 for lunch. Maya said she paid for dinner, but she corrected herself: Theo had paid the dinner bill.", 18.0),
        ("I paid £22 for a train ticket. I then quoted Omar's correction: \"I did not pay for the hotel; it was only a quote.\"", 22.0),
        ("Separately, I personally paid £13 for coffee.", 13.0),
        ("I paid £14 for a bus fare. I quoted Léa's correction: “I didn't pay for dinner; it was only a quote.”", 14.0)
    ])
    func aProvedIndependentPersonalPaymentKeepsItsAmount(_ text: String, _ amount: Double) {
        #expect(AssistantRouterRules.decide(utterance: text) == .verb(.log))
        #expect(LedgerSentenceRules.refusal(for: text) == nil)
        #expect(!LedgerSentenceRules.logRequestIsWithdrawn(text))
        #expect(!LedgerSentenceRules.thirdPartyPaymentNeedsClarification(text))
        let read = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
        #expect(read.canConfirm)
        #expect(read.amount == amount)
    }
    @Test("共同主体自身更正未知引语及外层撤回保持不可确认", arguments: [
        "Separately, Nora and I paid £9 for parking.",
        "Separately, I and Nora paid £9 for parking.",
        "Separately, Nora said I paid £9 for parking.",
        "Separately, I paid £9 for parking; I did not pay.",
        "I paid £22 for a train ticket. I correct that statement: \"I did not pay for the ticket; it was only a quote.\"",
        "I paid £22 for a train ticket. I then quoted my own correction: \"I did not pay for the hotel; it was only a quote.\"",
        "I paid £22 for a train ticket. I then quoted Omar's correction: \"You did not pay for the train ticket; it was only a quote.\"",
        "I paid £22 for a train ticket. I then quoted Omar's correction: \"I did not pay for the train; it was only a quote.\"",
        "I paid £22 for a train ticket. I then quoted Omar's correction: \"I did not pay for the hotel; it was only a quote.",
        "I paid £22 for a train ticket. I then quoted Omar's correction: \"I did not pay £70 for the hotel; it was only a quote.\"",
        "I paid £22 for a train ticket. I then quoted Omar's correction: \"I did not pay for the hotel; it was only a quote.\" Do not log it.",
        "I paid £22 for a train ticket. I then quoted Someone's correction: \"I did not pay for the hotel; it was only a quote.\"",
        "I paid £22 for a train ticket. I then quoted her correction: \"I did not pay for the hotel; it was only a quote.\"",
        "I paid £22 for a train ticket. I did not quote Omar's correction: \"I did not pay for the hotel; it was only a quote.\"",
        "I paid £22 for a train ticket. I then quoted Omar's correction: \"I did not pay for the hotel; it was only a quote, and you did not pay for the train.\"",
        "I paid £22 for a train ticket. I then quoted omar's correction: \"I did not pay for the hotel; it was only a quote.\"",
        "I paid £22 for a train ticket. I misspoke. I then quoted Omar's correction: \"I did not pay for the hotel; it was only a quote.\""
    ])
    func unprovedScopeCannotAuthorizeThePersonalExpense(_ text: String) {
        let read = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
        let effective = AssistantRouterRules.decide(utterance: text) == .verb(.log)
            && LedgerSentenceRules.refusal(for: text) == nil && read.canConfirm
        #expect(!effective)
    }
}


// 原公开静态反例 V23SR01 原文及新 source-informed 邻接控制；此前均未实测。
@Suite("v24引语内外完整单一付款事实")
struct AssistantV24CompletePaymentScopeTests {
    @Test("完整事实中的原始金额前后币种包装仍可证明", arguments: [
        ("I paid GBP 15 for lunch. I quoted Noor's correction: \"I did not pay for the hotel; it was only a quote.\"", 15.0),
        ("I paid 16 GBP for a pharmacy bill. I quoted Étienne's correction: “I didn't pay for parking; it was only a quote.”", 16.0)
    ])
    func aCompleteFactKeepsItsIndependentPayment(_ text: String, _ amount: Double) {
        #expect(LedgerSentenceRules.paymentConstraintView(text) != text)
        #expect(AssistantRouterRules.decide(utterance: text) == .verb(.log))
        #expect(LedgerSentenceRules.refusal(for: text) == nil)
        let read = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
        #expect(read.canConfirm)
        #expect(read.amount == amount)
    }
    @Test("并列事实对象与未知外层中缀不能被后缀宾语证明", arguments: [
        "I paid £22 for a train ticket. I then quoted Omar's correction: \"I did not pay for the train ticket, and you did not pay for the train ticket either, and I did not pay for the hotel; it was only a quote.\"",
        "I paid £22 for a train ticket. I then quoted Omar's correction: \"I did not pay for the train ticket and for the hotel; it was only a quote.\"",
        "I paid £22 for a train ticket. I then quoted Omar's correction: \"I did not pay for the train ticket (you did not pay for it either), only for the hotel; it was only a quote.\"",
        "I paid £22, or rather only quoted that price, for a train ticket. I then quoted Omar's correction: \"I did not pay for the hotel; it was only a quote.\"",
        "I paid £22 for a train ticket, but it was only the price for parking. I then quoted Omar's correction: \"I did not pay for the hotel; it was only a quote.\""
    ])
    func incompleteFactsKeepAllOriginalConstraints(_ text: String) {
        #expect(LedgerSentenceRules.paymentConstraintView(text) == text)
        let read = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
        let effective = AssistantRouterRules.decide(utterance: text) == .verb(.log)
            && LedgerSentenceRules.refusal(for: text) == nil && read.canConfirm
        #expect(!effective)
    }
}


@Suite("四族公开原句的交易证据边界")
struct PublicFourFamilyBoundaryTests {
    // 输入逐字来自 four-family-original-public-evidence-20261025.json 的 27 条原件。
    // 原期待保留在证据 JSON；以下新增安全断言由本轮业务裁定给出，不能冒称原语料已有。
    @Test("复合货币记号保留原币种与已说金额")
    func explicitCurrencyPrefixes() {
        let cases: [(String, Double)] = [
            ("The hotel charged me US$1,234.56 in one payment. Please log the actual dollar charge, with no conversion.", 1234.56),
            ("I spent US$23.17 at Stop & Shop on groceries. Stop & Shop is the store name printed on my receipt. Please log the purchase.", 23.17),
        ]
        for (text, amount) in cases {
            let d = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
            #expect(d.currency == "USD", "\(text)")
            #expect(d.amount == amount, "\(text)")
            #expect(d.canConfirm)
        }
    }

    @Test("模糊 cents 仍不能借主币种确认")
    func ambiguousCentsStillAsk() {
        let text = "I paid 250 cents for a download, but the bill never says whether those are US, Canadian or Australian cents. Please log it."
        let d = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
        #expect(d.amount == nil)
        #expect(!d.canConfirm)
    }

    @Test("混杂修改与原配置存疑句仍进澄清", arguments: [
        "Set the transport budget to £120—actually, don't change the budget—and change yesterday's taxi entry to £18 as well. Hold on, I haven't decided about either change.",
        "Schalte bitte die Budgetansicht ein. Die 100 € auf meinem Notizzettel sind nur ein Beispielwert für die Anzeige, keine Ausgabe.",
        "Pour novembre 2026, fixe mon budget courses à 200 €. C'est une limite mensuelle, pas une somme que j'ai dépensée.",
        "Dans ma liste d'idées cadeaux, j'ai écrit « lampe, environ 200 € ». C'est un repère de prix, je n'ai ni acheté la lampe ni demandé un budget dans l'application.",
        "Estou a pensar reservar 200 € para uma bicicleta, mas ainda não movi dinheiro nem quero criar nada. É só uma ideia para mais tarde."
    ])
    func existingConfigurationDoubtIsPreserved(_ text: String) {
        #expect(AssistantRouterRules.decide(utterance: text) == .unclear)
    }

    @Test("储蓄设想与没有订购的报价不生成交易", arguments: [
        "One day I'd like to have £1,000 tucked away for a weekend trip. I'm just thinking aloud, no setup or transfer today.",
        "Meine Kollegin sucht online nach einer Jacke und hat mir ein Angebot für 100 € geschickt. Ich schaue nur mit und bestelle nichts."
    ])
    func explicitNonTransactionsStayUnconfirmed(_ text: String) {
        let d = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
        #expect(!d.canConfirm)
        #expect(d.amount == nil)
        #expect(AssistantRouterRules.decide(utterance: text) == .unclear)
    }

    @Test("命名目标只进配置澄清，不能冒充全局目标额或存入", arguments: [
        "Create a savings goal called 'Coast weekend' with a £1,000 target. Show me the setup to confirm before you create it.",
        "Quero criar a meta «Bicicleta nova» com um objetivo de 2.000 €. Mostra-me a configuração para eu a confirmar antes de ficar criada."
    ])
    func namedGoalsDoNotBecomeGlobalGoalConfirmations(_ text: String) {
        let allKeys = CapabilityKey.allCases.map(\.rawValue)
        #expect(AssistantRouterRules.decide(utterance: text) == .verb(.configure))
        #expect(AssistantCapabilityMatcher.options(for: text, allKeys: allKeys).isEmpty)
        #expect(AssistantCapabilityMatcher.vetoedTopicChoices(for: text, allKeys: allKeys).isEmpty)
        let d = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
        #expect(!d.canConfirm)
    }

    @Test("仅收到或转发文件不能确认已付，也不冒称收入", arguments: [
        "Le syndic m'a envoyé l'avis d'échéance, 230 €",
        "Die Stadtwerke haben mir die Rechnung geschickt, 96 €",
        "El banco me envió el recibo de la tarjeta, 45 €",
        "A operadora enviou-me a fatura do telemóvel, 30 €",
        "房东把这个月的账单 2600 发给我了",
        "The council sent me the parking fine, £70",
        "My landlord forwarded me the repair invoice, £140",
        "My brother sent me his half of the electricity bill to pay, £45"
    ])
    func receivedDocumentsNeedPaymentEvidence(_ text: String) {
        #expect(LedgerSentenceRules.refusal(for: text) != .income)
        let d = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
        #expect(d.amountCandidateCount == 1)
        #expect(d.amount == nil)
        #expect(d.amountToken == nil)
        #expect(!d.canConfirm)
        #expect(AssistantRouterRules.decide(utterance: text) != .verb(.log))
    }

    @Test("已付发票仍是一笔支出，本人收到发票款仍按收入拒绝")
    func invoicePaymentDirectionControls() {
        let paid = "paid the plumber's invoice 180"
        #expect(LedgerSentenceRules.refusal(for: paid) == nil)
        let d = LedgerSentenceRules.resolve(utterance: paid, raw: [:], homeCurrency: "GBP")
        #expect(d.amount == 180)
        #expect(d.canConfirm)
        #expect(AssistantRouterRules.decide(utterance: paid) == .verb(.log))
        #expect(LedgerSentenceRules.refusal(for: "I was paid £180 for the March invoice") == .income)
    }

    @Test("回来、取回与背部按摩保留原支出金额")
    func backHasToModifyTheMoney() {
        let cases: [(String, Double)] = [
            ("got back from the gym, smoothie £4", 4),
            ("got my car back from the garage, £340 for the repair", 340),
            ("got 2 back massages at the spa, £80", 80),
        ]
        for (text, amount) in cases {
            #expect(LedgerSentenceRules.refusal(for: text) == nil, "\(text)")
            let d = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
            #expect(d.amount == amount, "\(text)")
            #expect(d.amountCandidateCount == 1)
            #expect(d.canConfirm)
        }
    }

    @Test("仅旅行回来维持域外，找零须询问最终实付")
    func changeIsNotARefundOrAnInferredExpense() {
        let travel = "got back from Paris yesterday"
        #expect(AssistantRouterRules.decide(utterance: travel) == .outOfScope)
        let change = "paid for the veg with a twenty and got 7 back in change"
        // 原期待 13 未被用户说出，不能改旧评分或据此做减法；此处仅钉本轮安全裁定。
        #expect(LedgerSentenceRules.refusal(for: change) != .refund)
        let d = LedgerSentenceRules.resolve(utterance: change, raw: [:], homeCurrency: "GBP")
        #expect(d.amount == nil)
        #expect(d.amountToken == nil)
        #expect(!d.canConfirm)
        #expect(AssistantRouterRules.decide(utterance: change) == .unclear)
    }
}

// 此组是审查补充机制控制，不属于原 27 条，也没有覆盖或重写它们的期待。
@Suite("四族修补的有限补充机制控制")
struct PublicFourFamilyMechanismControls {
    @Test("Root 补充：金额在 back 后仍是退款")
    func refundAmountAfterBack() {
        #expect(LedgerSentenceRules.refusal(for: "I got back £20") == .refund)
    }

    @Test("作者补充：同一共享表识别其他复合记号")
    func anotherCompositeCurrencyUsesTheSameMechanism() {
        let d = LedgerSentenceRules.resolve(utterance: "AU$9", raw: [:], homeCurrency: "GBP")
        #expect(d.currency == "AUD")
        #expect(d.amount == 9)
    }

    @Test("作者补充：冲突明确记号不能按候选排序挑币种")
    func conflictingCompositeCurrenciesNeedClarification() {
        let text = "US$ / AU$9"
        #expect(LedgerSentenceRules.currencyPrior(text, from: ["USD", "AUD"]) == nil)
        #expect(LedgerSentenceRules.currencyPrior(text, from: ["AUD", "USD"]) == nil)
        let d = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
        #expect(d.amount == nil)
        #expect(!d.canConfirm)
    }
}

// Root 认可的独立公开审查三条原文；未改原 27＋5 条或其期待。
@Suite("四族独立审查三条安全边界")
struct PublicFourIndependentReviewTests {
    @Test("back 后金额修饰只澄清，不能成为支出或扩大退款判定")
    func modifiedPostBackMoneyNeedsClarification() {
        let text = "I got back exactly £20"
        #expect(LedgerSentenceRules.refusal(for: text) != .refund)
        let d = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
        #expect(d.amount == nil)
        #expect(d.amountToken == nil)
        #expect(!d.canConfirm)
        #expect(AssistantRouterRules.decide(utterance: text) == .unclear)
    }

    @Test("目标名称尾置仍不能替换成全局目标额确认")
    func trailingGoalNameStillNeedsCapabilityClarification() {
        let text = "Create a savings goal with a £1,000 target called 'Coast weekend'."
        let keys = CapabilityKey.allCases.map(\.rawValue)
        #expect(AssistantRouterRules.decide(utterance: text) == .verb(.configure))
        #expect(AssistantCapabilityMatcher.options(for: text, allKeys: keys).isEmpty)
        #expect(AssistantCapabilityMatcher.vetoedTopicChoices(for: text, allKeys: keys).isEmpty)
        let d = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
        #expect(!d.canConfirm)
    }

    @Test("复合记号与既有明确 ISO 码冲突也不能确认金额")
    func compositeAndISOCodeShareTheCurrencyConflictGuard() {
        let text = "US$ / EUR 9"
        #expect(LedgerSentenceRules.currencyPrior(text, from: ["USD", "EUR"]) == nil)
        #expect(LedgerSentenceRules.currencyPrior(text, from: ["EUR", "USD"]) == nil)
        let d = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
        #expect(d.amount == nil)
        #expect(!d.canConfirm)
    }
}

// v26（2026-10-30）：c8ab99fa 把英文收回形状收紧成「金额紧挨 back」之后漏掉的钱名词收回句，与「先只记我自己的支出」压报销档。
// 公开原句逐字取自 p02-refund.en.json（p02-en-07 / p02-en-13 / p02-en-37）与 fresh-blind-dev 20261022（fbd-20261022-fr-08-a）；
// 其余是本轮实现者自写的同族推广（读过词表，⛔ 非盲写），同一批句子在 scripts/ailab/audit-corpus/refund-kind-dev-20261030.json。
@Suite("v26 退款钱名词形状与只记本人支出")
struct AssistantV26RefundMoneyNounTests {
    @Test("公开 p02-en-07 / p02-en-13：收回的押金拒退款，不是同额支出草稿")
    func publicDepositRefundsAreRefused() {
        for text in ["the £60 deposit came back", "got my £100 deposit back from the landlord"] {
            #expect(LedgerSentenceRules.refusal(for: text) == .refund, "\(text)")
            #expect(!LedgerSentenceRules.nonTransactionAmountNeedsClarification(text), "\(text)")
            #expect(AssistantRouterRules.decide(utterance: text) == .verb(.log), "\(text)")
        }
    }

    @Test("钱名词夹在金额与收回关系之间、或与尾巴金额同位，仍拒退款", arguments: [
        "the £75 bond came back", "got my £250 security deposit back from the letting agent",
        "my holding deposit was returned, £150", "the deposit came back, £300", "got the deposit back from the landlord, £100",
        "got back my deposit, £80", "the £12 overcharge was credited back", "got £60 of my deposit back",
        "the hotel returned my £80 deposit", "my deposit of £100 was returned", "the money came back from eBay, £18",
        "got the £15 delivery charge back", "my bond came back £400", "the landlord gave me my £100 deposit back",
        "got back the full £100 deposit", "got half my deposit back, £50", "security deposit back from the letting agent, £400"
    ])
    func moneyNounRefundsAreRefused(_ text: String) {
        #expect(LedgerSentenceRules.refusal(for: text) == .refund)
        #expect(AssistantRouterRules.decide(utterance: text) == .verb(.log))
    }

    @Test("收回关系在场但金额不闭合：只澄清，不落成可确认支出", arguments: [
        "the £200 sofa went back to IKEA", "the sofa went back to IKEA, £200", "got my bond back £400 after 3 weeks",
        "landlord returned the deposit, £100", "paid the £60 deposit which came back", "it came back, £60"
    ])
    func unresolvedComeBackMoneyNeedsClarification(_ text: String) {
        let d = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
        #expect(d.amount == nil)
        #expect(d.amountToken == nil)
        #expect(!d.canConfirm)
        #expect(AssistantRouterRules.decide(utterance: text) == .unclear)
    }

    @Test("回程消费、取回物品、付押金与背部按摩照记原金额")
    func travelRetrievalAndDepositPaymentsStayExpenses() {
        let cases: [(String, Double)] = [
            ("got a taxi back, £15", 15), ("got my car back from the garage, £340", 340),
            ("went back to Tesco for milk, £3", 3), ("paid a £60 deposit for the van hire", 60),
            ("got 2 back massages at the spa, £80", 80), ("fare back home, £12", 12),
            ("paid the deposit back to the tenant, £500", 500),
        ]
        for (text, amount) in cases {
            #expect(LedgerSentenceRules.refusal(for: text) == nil, "\(text)")
            let d = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
            #expect(d.amount == amount, "\(text)")
            #expect(d.canConfirm, "\(text)")
            #expect(AssistantRouterRules.decide(utterance: text) == .verb(.log), "\(text)")
        }
    }

    @Test("既有边界不动：back 后修饰金额、cash back 与 a + 车费都只澄清", arguments: [
        "I got back exactly £20", "got £20 cash back at Tesco", "got a £24 fare back to Leeds"
    ])
    func existingBackBoundariesStay(_ text: String) {
        #expect(LedgerSentenceRules.refusal(for: text) != .refund)
        let d = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
        #expect(d.amount == nil)
        #expect(!d.canConfirm)
        #expect(AssistantRouterRules.decide(utterance: text) == .unclear)
    }

    @Test("公开 fbd-20261022-fr-08-a：明说先只记本人支出，草稿不推报销档")
    func explicitOwnExpenseSuppressesReimbursable() {
        let text = "J'ai avancé 84 € pour la location des vélos de notre groupe. Les autres me rembourseront plus tard ; prépare seulement ma dépense pour l'instant."
        // 档位词表照旧认出「avancé」；压档只发生在草稿这一格。
        #expect(LedgerSentenceRules.kind(for: text) == .reimbursable)
        #expect(LedgerSentenceRules.ownExpenseOnlyRequested(text))
        #expect(LedgerSentenceRules.refusal(for: text) == nil)
        #expect(AssistantRouterRules.decide(utterance: text) == .verb(.log))
        let d = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "EUR")
        #expect(d.kind == nil)
        #expect(d.amount == 84)
        #expect(d.currency == "EUR")
        #expect(d.canConfirm)
        #expect(!d.shared)
    }

    @Test("六语「只记我的支出」都压报销档，金额与币种照用户说的", arguments: [
        ("我先垫了 120 块午饭钱，先只记我的支出", 120.0, "CNY"),
        ("Fronted £45 for the team taxi, they'll sort me out later — just log my expense for now.", 45.0, "GBP"),
        ("J'ai avancé 60 € pour le pique-nique de l'équipe ; enregistre seulement ma dépense pour l'instant.", 60.0, "EUR"),
        ("Ich habe 84 € für die Fahrräder unserer Gruppe ausgelegt; erst mal nur meine Ausgabe.", 84.0, "EUR"),
        ("Adelanté 84 € por las bicis del grupo; apunta solo mi gasto por ahora.", 84.0, "EUR"),
        ("Adiantei 84 € pelas bicicletas do grupo; regista só a minha despesa por agora.", 84.0, "EUR")
    ])
    func ownExpenseInstructionInSixLanguages(_ text: String, _ amount: Double, _ home: String) {
        #expect(LedgerSentenceRules.kind(for: text) == .reimbursable)
        let d = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: home)
        #expect(d.kind == nil)
        #expect(d.amount == amount)
        #expect(d.currency == home)
        #expect(d.canConfirm)
        #expect(!d.shared)
    }

    @Test("没有指令、指令被否定或只说份额：垫付照旧推报销档", arguments: [
        ("替同事垫付了 120 午饭 她说转我", "CNY"),
        ("替同事垫付了 120 午饭，不要只记我的支出", "CNY"),
        ("我先垫了 300 块团建费用，只记我的那部分", "CNY"),
        ("J'ai avancé 84 € pour la location des vélos de notre groupe. Les autres me rembourseront plus tard.", "EUR"),
        ("Fronted £45 for the team taxi, I'll claim it back.", "GBP"),
        ("Fronted £45 for the taxi, just log my expense claim", "GBP")
    ])
    func reimbursableInferenceUnchangedWithoutInstruction(_ text: String, _ home: String) {
        #expect(!LedgerSentenceRules.ownExpenseOnlyRequested(text))
        let d = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: home)
        #expect(d.kind == .reimbursable)
    }

    @Test("只压报销档：借出与充值不受「只记我的支出」影响")
    func otherKindsAreNotSuppressed() {
        let lent = LedgerSentenceRules.resolve(utterance: "Lent Tom £50 for the concert, just log my expense for now.", raw: [:], homeCurrency: "GBP")
        #expect(lent.kind == .loan)
        let topUp = LedgerSentenceRules.resolve(utterance: "Topped up my Gym card with £20, just log my expense for now", raw: [:], homeCurrency: "GBP")
        #expect(topUp.kind == .topUp)
    }
}

// MARK: - v27 钱回到我手里（2026-10-31）

// v27（2026-10-31）：assistant-2 的范围裁定「进来的钱永远不能变成一张支出草稿」+ 在案裁定 P-02（明确的退款句拒退款、指路表单的退款开关；
// 方向读不出只问一句）。标「盲写」的原句逐字取自 scripts/ailab/audit-corpus/refund-blind-dev-20261031.json（写的人没读过词表 / 源码 / 语料；
// ⛔ 只当 dev，⛔ 不是 held-out）；标「抽查」的四句是 v26 README §6 与 v26 验证报告 §7 点名、v24 / 44a3d026 / v26 三版都落成可确认支出的句子；
// 其余是本轮实现者自写的同族推广（读过词表，⛔ 非盲写）。机制与改前改后实测见
// docs/validation/release-followup-2026-10-11/round2-2026-10-18/assistant-2/v27-money-back-20261031/README.md。
@Suite("v27 钱回到我手里：六语退款形状、只问一句与改动词抢路由")
struct AssistantV27MoneyBackTests {

    @Test("钱回到我手里：记账那一跳拒退款，路由落记账（拒绝→写入的红读者）", arguments: [
        // 盲写：v26 落成可确认的同额支出草稿
        "Landlord finally returned my deposit, £950 landed in my account this morning",
        "£14.20 back from Deliveroo for the order that never turned up",
        "Mon proprio m'a enfin rendu ma caution : 850 €",
        "Zara m'a recrédité 39,95 € sur ma carte après le retour du pull",
        "Carrefour m'avait débité en double, les 52,10 € ont été remboursés",
        "Le loueur m'a restitué la caution de la voiture : 300 € sont revenus sur mon compte",
        "Toaster zu MediaMarkt zurückgebracht, 34,99 € sind wieder auf der Karte",
        "Eventim hat das Geld fürs abgesagte Konzert zurückgebucht: 79,90 EUR",
        "Me cobraron de más en el Mercadona y me han devuelto 6,40 €",
        "Me han abonado 45 € en la tarjeta por la chaqueta que devolví en Mango",
        "Reembolso da TAP: 187 € pelo voo cancelado",
        "Foram-me creditados 15 € no cartao por causa da encomenda cancelada",
        "Estornaram-me 19,99 € de uma cobrança indevida da Vodafone",
        // 盲写：v26 拒成收入（退回来的钱 ⛔ 不是收入）
        "Mir wurden 12,50 € gutgeschrieben, weil Rewe doppelt abgebucht hatte",
        "Recebi de volta os 300 € da caução do carro alugado",
        // 抽查：三版都写入
        "Ryanair sent £45 back", "John Lewis put £30 back on my card",
        "the £60 deposit is back in my account", "paid the £60 deposit, it came back",
        // 实现者自写同族
        "Currys sent the £30 back to my card", "put down a £200 deposit, got it back today",
        "La caution de 600 € m'a été rendue", "600 € Kaution zurück vom Vermieter",
        "£25 is back on my Visa", "£9.99 credited to my card for the cancelled order",
        "Los 40 € ya están de vuelta en mi cuenta", "Os 40 € voltaram para a minha conta",
    ])
    func moneyBackIsRefusedAsRefund(_ text: String) {
        #expect(LedgerSentenceRules.refusal(for: text) == .refund)
        #expect(AssistantRouterRules.decide(utterance: text) == .verb(.log))
    }

    @Test("被改动词 / 配置标记抢走的退款句送回记账那一跳拒退款", arguments: [
        // 盲写：v26 落改动词（me ha devuelto / zurückbekommen / zurückgezahlt / m'a remboursé / 刚刚）、配置（取消）或 chips
        "航班取消，东航原路退回 1260 元",
        "超市收银多扣了我15块，刚刚退回来了",
        "La SNCF m'a remboursé mon billet, train supprimé : 67 EUR",
        "Kaution von der alten Wohnung zurück bekommen, 1.200 €",
        "Die Bahn hat mir 38,40 € fürs Ticket zurückgezahlt, der Zug ist ausgefallen",
        "Leergut weggebracht und 3,75 € Pfand zurückbekommen",
        "Zara me ha devuelto 25,95 € por las zapatillas que devolví",
        "El casero por fin me ha devuelto la fianza, 900 €",
        "Glovo me ha devuelto 14,50 € del pedido que nunca llegó",
        "Mi primo me ha devuelto los 150 € de la bici vieja que le compré, porque estaba rota",
        "Cobraram-me a dobrar no Continente e já me devolveram 7,80 €",
        // 公开 p02-zh-18（v26 落配置、候选为空）
        "取消订单，退回 128 到余额",
    ])
    func hijackedRefundsRouteToLog(_ text: String) {
        // 接手只发生在 `decideWithEvidence`：`prior(_:)` 照旧是改 / 配 / 空（它另有 Siri 交接与多轮层两个读者，碑在 `moneyBackRescuesLogRoute`）。
        #expect(AssistantRouterRules.prior(text)?.verb != .log)
        #expect(AssistantRouterRules.moneyBackRescuesLogRoute(text))
        #expect(LedgerSentenceRules.refusal(for: text) == .refund)
        #expect(AssistantRouterRules.decide(utterance: text) == .verb(.log))
    }

    @Test("钱回来的形状在场、方向读不出：只问一句，⛔ 不起可确认草稿", arguments: [
        ("I put £30 back on my card", "GBP"), ("£30 back from the airport", "GBP"),
        ("£45 back from Ryanair", "GBP"), ("£950 landed in my account this morning", "GBP"),
        ("paid £60 for the parcel, it came back", "GBP"), ("Caiu na conta 950 €", "EUR"),
    ])
    func ambiguousMoneyBackAsks(_ text: String, _ home: String) {
        #expect(LedgerSentenceRules.refusal(for: text) == nil)
        #expect(LedgerSentenceRules.moneyBackDirectionNeedsClarification(text))
        let d = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: home)
        #expect(d.amount == nil)
        #expect(d.amountToken == nil)
        #expect(!d.canConfirm)
        #expect(AssistantRouterRules.decide(utterance: text) == .unclear)
    }

    @Test("支出同形句照记用户说的那个数（盲写 dev 六语 35 句 + 自写对照）")
    func spendHomographsKeepTheirAmount() {
        // ⚠️ v28 范围 D（主会话转达的裁定，2026-10-31）：只靠剪掉 v27 描述词才变成草稿的五句（退款保障 / refund cover / 货到付款 ×2 / 自己寄回的运费）
        //   改落「问一句」，搬到 `AssistantV28EntryCommandTests.descriptorStripAloneNeverConfirms` 去钉 ⇒ 这里不再要求它们可确认。
        let cases: [(String, Double, String)] = [
            ("返程机票 860 元", 860, "CNY"), ("打车回来 46 块", 46, "CNY"), ("做了个肩背按摩，168", 168, "CNY"),
            ("交了 2000 块租房押金", 2000, "CNY"),
            ("Back massage at the spa, £55", 55, "GBP"), ("Off-peak return to Brighton £24.60", 24.6, "GBP"),
            ("Uber back from Heathrow was £68", 68, "GBP"), ("Paid the £400 holding deposit on the new flat today", 400, "GBP"),
            ("£3.95 at the Post Office to send the faulty boots back", 3.95, "GBP"),
            ("Billet aller-retour Paris-Lyon : 89 €", 89, "EUR"), ("Taxi pour le retour de l'aéroport, 45 €", 45, "EUR"),
            ("Acheté des fleurs pour rendre visite à mamie, 18 €", 18, "EUR"),
            ("J'ai payé 135 € pour récupérer ma voiture à la fourrière", 135, "EUR"),
            ("Versé une caution de 500 € pour la location de l'appart", 500, "EUR"),
            ("Supplément de 12 € pour avoir un billet de train remboursable", 12, "EUR"),
            ("Rückfahrkarte nach Hamburg 49,90 €", 49.9, "EUR"), ("Taxi zurück vom Flughafen, 42 €", 42, "EUR"),
            ("Rückenmassage beim Physio, 55 €", 55, "EUR"), ("Hab die Kaution für die Ferienwohnung überwiesen: 400 €", 400, "EUR"),
            ("DHL-Rücksendung selbst bezahlt, 6,99 €", 6.99, "EUR"), ("Jacke zurücklegen lassen und 20 € angezahlt", 20, "EUR"),
            ("Billete de ida y vuelta a Sevilla, 64 €", 64, "EUR"), ("Recargué el abono transporte, 20 €", 20, "EUR"),
            ("He pagado 600 € de fianza por el piso nuevo", 600, "EUR"),
            ("Taxi de vuelta a casa, 18,50 €", 18.5, "EUR"), ("Pagué 150 € para recuperar el coche del depósito de la grúa", 150, "EUR"),
            ("Bilhete de ida e volta para o Porto, 32 €", 32, "EUR"), ("Paguei 4,50 € de portes para devolver as calças", 4.5, "EUR"),
            ("Paguei 500 € de caução pelo apartamento", 500, "EUR"), ("Táxi para regressar ao hotel, 18 €", 18, "EUR"),
            ("Fui dar uma volta de barco no Tejo, 25 €", 25, "EUR"),
            // 自写对照：回程、存钱、退款保障 / 货到付款 / 寄回运费这几个商品名
            ("Took a taxi back from the airport, £30", 30, "GBP"), ("Got the train back from London, £45", 45, "GBP"),
            ("£2.50 back on the bus", 2.5, "GBP"), ("£50 went on my card at Tesco", 50, "GBP"),
            ("Paid the deposit back to the tenant, £500", 500, "GBP"), ("I returned the £500 deposit to the tenant", 500, "GBP"),
            ("买了退票险 20 元", 20, "CNY"),
            ("Kaution für die Wohnung überwiesen, 900 €", 900, "EUR"),
        ]
        for (text, amount, home) in cases {
            #expect(LedgerSentenceRules.refusal(for: text) == nil, "\(text)")
            #expect(!LedgerSentenceRules.moneyBackDirectionNeedsClarification(text), "\(text)")
            let d = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: home)
            #expect(d.amount == amount, "\(text)")
            #expect(d.currency == home, "\(text)")
            #expect(d.canConfirm, "\(text)")
            #expect(AssistantRouterRules.decide(utterance: text) == .verb(.log), "\(text)")
        }
    }

    @Test("存钱进储蓄账户不是钱回来：照旧是一张存钱草稿")
    func savingsDepositIsNotMoneyBack() {
        let text = "£500 went into my savings account"
        #expect(LedgerSentenceRules.refusal(for: text) == nil)
        #expect(!LedgerSentenceRules.moneyBackDirectionNeedsClarification(text))
        let d = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
        #expect(d.amount == 500)
        #expect(d.kind == .savingsDeposit)
        #expect(d.canConfirm)
    }

    @Test("退款描述词剪掉之后，同句真正的退款说法照旧拒", arguments: [
        "Me han devuelto los 35 € del pedido contra reembolso",
        "Got a £6.50 refund for the refund protection",
        "退货退款了，退货寄回去的运费也退了 12 元",
    ])
    func descriptorStripKeepsGenuineRefunds(_ text: String) {
        #expect(LedgerSentenceRules.refusal(for: text) == .refund)
    }

    @Test("本轮唯一的「拒绝 → 草稿」闸：带改账 / 删账指令的描述词句照 v26 拒退款，⛔ 不被读成一张新支出", arguments: [
        "borra el gasto contra reembolso de 35 €", "cambia el pedido contra reembolso de 35 € a Compras",
        "apaga a despesa contra reembolso de 20 €", "delete the refund protection £6.50",
        "supprime l'envoi contre remboursement de 12 €", "把退货寄回去的运费 12 元删掉",
        // 代词粘连 / 连字符的祈使（只有动词表时这两句西语落成 35 / 6 的新支出草稿）
        "quítalo, el pedido contra reembolso de 35 €", "suprímelo: envío contra reembolso de 6 €",
        "apaga-o: encomenda contra reembolso de 20 €", "supprime-la : commande contre remboursement de 12 €",
        "scrap the refund protection, £6.50",
    ])
    func descriptorCommandsKeepRefusing(_ text: String) {
        #expect(LedgerSentenceRules.refusal(for: text) == .refund)
        #expect(LedgerSentenceRules.refundDescriptorsStripped(text) == LedgerSentenceRules.refundDescriptorPatterns.reduce(text) {
            $0.icuReplacingOccurrences(of: $1, with: " ", options: .regularExpression)
        })
    }

    @Test("描述词主闸：句里没说「我付了 / 买了」⇒ 照 v26 拒退款（含删 / 改账的表外说法）", arguments: [
        "Envío contra reembolso, 6 €", "Colis envoyé contre remboursement, 12 €", "退货寄出去的邮费 8 块",
        "Ese pedido contra reembolso de 35 €, fuera", "el pedido contra reembolso de 35 € sobra",
        "Pedido contra reembolso de 35 € pendiente de entrega",
    ])
    func descriptorWithoutSpendEvidenceKeepsRefusing(_ text: String) {
        #expect(LedgerSentenceRules.refusal(for: text) == .refund)
        #expect(LedgerSentenceRules.refundDescriptorsStripped(text) == LedgerSentenceRules.refundDescriptorPatterns.reduce(text) {
            $0.icuReplacingOccurrences(of: $1, with: " ", options: .regularExpression)
        })
    }

    @Test("门 A 还款与报销差额照旧落改动词（WaveFourCoverageTests 的门面句）；记账那一跳（Siri 那一路）拒退款、不起草稿", arguments: [
        "Paul hat mir die 300 zurückgezahlt", "Paul me ha devuelto los 300 que me debía",
        "solo me han devuelto 30", "só me devolveram 30", "Mi hermana me ha devuelto los 90 € que le presté",
    ])
    func repaymentsAndClaimShortfallsStayEdits(_ text: String) {
        #expect(!AssistantRouterRules.moneyBackRescuesLogRoute(text))
        #expect(AssistantRouterRules.decide(utterance: text) == .verb(.edit))
        #expect(LedgerSentenceRules.refusal(for: text) == .refund)
    }

    @Test("改账指令里的退款词照旧落改动词")
    func refundEditCommandStaysEdit() {
        #expect(!AssistantRouterRules.moneyBackRescuesLogRoute("把那笔退款改成 30"))
        #expect(AssistantRouterRules.decide(utterance: "把那笔退款改成 30") == .verb(.edit))
    }
}

@Suite("v28 删 / 改那一笔的指令、门 A 线索、中文本人购买与「只靠剪描述词」只问一句")
struct AssistantV28EntryCommandTests {

    @Test("删账指令（六语、礼貌 / 代词粘连 / 宾语在前 / 可分动词）落改动词、单笔层落 deleteOne；Siri 那一路交给助手（⛔ 不再是一张新支出草稿）", arguments: [
        // v27 new-findings NF-v27-1 的复现句
        "borra el gasto de 35 €", "elimina el gasto de 35 €", "apaga a despesa de 20 €", "supprime la dépense de 12 €",
        "delete the £35 expense", "lösche die Ausgabe von 35 €",
        // 盲写 dev 集 set C 同族（宾语在前 + 代词回指 / 连字符 / 可分动词 / 省略名词）
        "el gasto de 35 €, bórralo", "A despesa de 18 € na Primark, apaga-a", "La dépense de 23 € chez Picard, supprime-la stp",
        "Die 11,99 von Disney+, lösch sie bitte", "that £23 Uber on Friday, get rid of it pls",
        "Please take the £15.80 cinema tickets off, I put them in by mistake", "nimm die 14,90 fürs Kino raus, hab ich doppelt eingetragen",
        "undo the £4.20 I just added", "quita lo de 15 pavos del parking",
        // 中文：宾语是「的支出 / 的记录」（「那笔」那一族早就落改动词）
        "删掉 35 元的支出", "把 35 元的支出删掉", "删除昨天 35 块的记录",
    ])
    func deleteCommandsRouteToEdit(_ text: String) {
        #expect(AssistantRouterRules.decide(utterance: text) == .verb(.edit))
        #expect(AssistantRouterRules.prior(text)?.verb == .edit)
        #expect(EntryEditRules.actionPrior(text) == .deleteOne)
    }

    @Test("改账指令（带金额）落改动词：改数 / 改分类 / 句末「bitte korrigieren」", arguments: [
        "change the £35 expense to £30", "Move the £18.40 Uber to Transport", "mark the £35 expense as reimbursable",
        "cambia el gasto de 35 € a 30 €", "mets les 48 € du resto dans la catégorie Loisirs",
        "verschieb die 16 € vom Taxi in die Kategorie Verkehr", "Die 70 € fürs Tanken waren eigentlich 77,50 €, bitte korrigieren",
        "muda a despesa de 27 € do Pingo Doce para 29,40", "35 元的支出改成 30",
    ])
    func editCommandsRouteToEdit(_ text: String) {
        #expect(AssistantRouterRules.decide(utterance: text) == .verb(.edit))
        #expect(AssistantRouterRules.prior(text)?.verb == .edit)
    }

    @Test("被否定 / 问句 / 过去时 / 删了又记 / 回指刚说的那一笔：只问一句（⛔ 草稿、⛔ 交给改动词那一跳）", arguments: [
        "don't delete the £35 expense", "no borres el gasto de 35 €", "ne supprime pas la dépense de 12 €",
        "não apagues a despesa de 20 €", "lösche die Ausgabe von 35 € nicht", "did I delete the £35 expense?",
        "I deleted the £35 expense", "borré el gasto de 35 €", "delete the £35 expense and log £30 instead",
        "Paid £6.50 for lunch, scrap that", "不要删掉 35 元的支出", "35 元的那笔删了吗", "我已经删了 35 元的那笔",
    ])
    func vetoedEntryCommandsAsk(_ text: String) {
        #expect(AssistantRouterRules.decide(utterance: text) == .unclear)
        #expect(AssistantRouterRules.prior(text)?.verb != .log)
    }

    @Test("批量说法照旧走批量那条路（单笔层不接手）", arguments: [
        "elimina todos los gastos de 35 €", "supprime toutes les dépenses de 12 €", "lösche alle Ausgaben von 35 €",
        "apaga todas as despesas de 20 €",
    ])
    func bulkDeleteFormsStayBulk(_ text: String) {
        #expect(AssistantRouterRules.decide(utterance: text) == .verb(.edit))
        #expect(EntryEditRules.actionPrior(text) == nil)
    }

    @Test("删 / 改同形的真支出照记用户说的那个数（搬家车、取消费、换轮胎、回程票、去除 / 移除 / 灭火器 / 卸甲水 …）")
    func lookalikeSpendsKeepTheirAmount() {
        let cases: [(String, Double, String)] = [
            ("£180 for the removal van to the new flat", 180, "GBP"), ("dentist charged me a £30 late cancellation fee", 30, "GBP"),
            ("£96 at Kwik Fit for changing two tyres", 96, "GBP"), ("return ticket to Brighton, £27.40", 27.4, "GBP"),
            ("laser hair removal session £65", 65, "GBP"), ("Paid the council 45 pounds to remove our old mattress and sofa", 45, "GBP"),
            ("removal van £120", 120, "GBP"), ("cancellation fee £5", 5, "GBP"), ("changing tyres £120", 120, "GBP"),
            ("45 € de frais d'annulation pour l'hôtel, super…", 45, "EUR"), ("50 € pour l'enlèvement du vieux canapé", 50, "EUR"),
            ("Tattooentfernung, zweite Sitzung: 150 €", 150, "EUR"), ("39 € Stornogebühr beim Reisebüro, ärgerlich", 39, "EUR"),
            ("Feuerlöscher fürs Auto gekauft, 29,90 €", 29.9, "EUR"), ("Nagellackentferner bei dm 2,45 €", 2.45, "EUR"),
            ("Umzug 800 €", 800, "EUR"), ("Entfernung des Baums 200 €", 200, "EUR"),
            ("eliminación de una verruga en el dermatólogo, 90 €", 90, "EUR"), ("tasa de anulación 15 €", 15, "EUR"),
            ("goma de borrar y un cuaderno, 2,40 €", 2.4, "EUR"), ("Pagué 80 € por la retirada del sofá viejo", 80, "EUR"),
            ("Cena 35 €, ponlo en Ocio", 35, "EUR"), ("remoção de entulho da obra, 120 €", 120, "EUR"),
            ("taxa de cancelamento do Airbnb, 35 €", 35, "EUR"), ("tira-nódoas no Lidl 3,99 €", 3.99, "EUR"),
            ("apagador para o quadro branco, 4,50 €", 4.5, "EUR"), ("今天搬家，搬家公司收了我680", 680, "CNY"),
            ("高铁退票扣了24块手续费", 24, "CNY"),
        ]
        for (text, amount, home) in cases {
            #expect(LedgerSentenceRules.refusal(for: text) == nil, "\(text)")
            let d = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: home)
            #expect(d.amount == amount, "\(text)")
            #expect(d.currency == home, "\(text)")
            #expect(d.canConfirm, "\(text)")
            #expect(AssistantRouterRules.decide(utterance: text) == .verb(.log), "\(text)")
        }
    }

    @Test("门 A：人把欠我的 / 我先垫的钱还了、或只还了一部分 ⇒ 改动词（不送回记账那一跳，⛔ 也不是一张支出草稿）", arguments: [
        // `WaveFourCoverageTests` 的门面句（b0677606 起被 `<refund-fact>` 送进记账那一跳拒退款，NF-v27-4）
        "Paul m'a remboursé les 300 qu'il me devait", "O Paulo devolveu-me os 300 que me devia", "ils m'ont seulement remboursé 30",
        // set C 同族：v27 落成可确认草稿（40 / 100）或拒退款 / 拒收入
        "Jake finally sent me the £40 he owed me for the gig tickets", "老李只还了我100，剩下的还欠着",
        "O Rui já me pagou os 38 € que me devia", "Mon père m'a remboursé les 85 € que j'avais avancés pour le resto de dimanche",
        "A Inês só me devolveu 25 € até agora, ainda me deve o resto", "Carlos me devolvió los 20 € que le presté",
    ])
    func doorARepaymentsLandOnEdit(_ text: String) {
        #expect(AssistantRouterRules.doorARepaymentCue(text))
        #expect(!AssistantRouterRules.moneyBackRescuesLogRoute(text))
        #expect(AssistantRouterRules.prior(text)?.verb == .edit)
        #expect(AssistantRouterRules.decide(utterance: text) == .verb(.edit))
    }

    @Test("商户退款照旧拒退款：v24 / 44a3d026 / v26 都写入的四句、商户的部分退款", arguments: [
        "Ryanair sent £45 back", "John Lewis put £30 back on my card", "the £60 deposit is back in my account",
        "paid the £60 deposit, it came back", "Amazon only refunded £30 for the order",
        "Zara m'a seulement remboursé 30 € pour le pull", "La SNCF m'a remboursé mon billet, train supprimé : 67 EUR",
    ])
    func merchantRefundsStayRefused(_ text: String) {
        #expect(!AssistantRouterRules.doorARepaymentCue(text))
        #expect(LedgerSentenceRules.refusal(for: text) == .refund)
        #expect(AssistantRouterRules.decide(utterance: text) == .verb(.log))
    }

    @Test("中文本人购买：句首就是买 / 入手 / 改 / 换 … ⇒ 照记用户说的数（NF-v27-2）")
    func firstPersonZhPurchasesKeepAmount() {
        let cases: [(String, Double)] = [
            ("买退烧药花了 32 元", 32), ("买感冒药花了36", 36), ("买退烧贴花了 32 元", 32), ("入手了一副降噪耳机，花了899", 899),
            ("买电影票花了¥76", 76), ("改裤脚花了20块钱", 20), ("换手机屏幕花了350", 350), ("我买退烧药花了 32 元", 32),
            ("购买打印纸用了45元", 45),
        ]
        for (text, amount) in cases {
            #expect(!LedgerSentenceRules.thirdPartyPaymentNeedsClarification(text), "\(text)")
            let d = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "CNY")
            #expect(d.amount == amount, "\(text)")
            #expect(d.canConfirm, "\(text)")
            #expect(AssistantRouterRules.decide(utterance: text) == .verb(.log), "\(text)")
        }
    }

    @Test("中文第三方付款照旧问一句（含「用了」那一族：修前是一张可确认的支出草稿）", arguments: [
        "我妈买药花了 32 元", "同事买咖啡花了 30", "他买票用了 200", "我弟买球鞋用了799", "我爸买鱼竿花了280", "室友买奶茶花了18",
        "配偶买药花了 32", "买票他花了 200",
    ])
    func thirdPartyZhPayersAsk(_ text: String) {
        #expect(LedgerSentenceRules.thirdPartyPaymentNeedsClarification(text))
        let d = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "CNY")
        #expect(d.amount == nil)
        #expect(!d.canConfirm)
    }

    @Test("范围 D：只靠剪掉 v27 描述词才从退款拒绝变成草稿的句子 ⇒ 只问一句（⛔ 可确认草稿）", arguments: [
        // 独立验证否决 v27 的对抗句（验证单元自写的 dev 材料）：带描述词的删 / 改账指令
        ("Pagué 35 € contra reembolso, eso fuera", "EUR"), ("Pagué 40 € contra reembolso, ese no cuenta", "EUR"),
        ("Pagué 30 € contra reembolso, no lo quiero en la lista", "EUR"), ("Paguei 35 € contra reembolso, esquece essa", "EUR"),
        ("Paguei 35 € contra reembolso, isso não conta", "EUR"), ("J'ai payé 12 € contre remboursement, oublie celle-là", "EUR"),
        ("J'ai payé 8 € d'assurance remboursement, raye ça", "EUR"), ("Paid £6.50 for refund protection, never mind that", "GBP"),
        ("Paid £6.50 for refund protection, take it off the list", "GBP"), ("Paid £18 for refund protection, that one shouldn't be there", "GBP"),
        ("Pagué 18 € contra reembolso, en realidad fueron 15", "EUR"), ("Paguei 18 € de seguro de reembolso, foi engano", "EUR"),
        ("J'ai payé 18 € d'assurance remboursement, c'était une erreur", "EUR"), ("退款保障付了 18 块，其实是 15 块", "CNY"),
        // 钱进来（付 / 买的是保障，金额却是赔付）
        ("买了退款保障，赔给我 50 块", "CNY"), ("Bought refund protection, it covered £90 when the gig was cancelled", "GBP"),
        ("付了退款保障，商家补了我 90 块", "CNY"),
        // 裁定接受的代价：v27 只靠剪描述词救回的支出（set A 四句 + v27 自写对照一句）落问一句
        ("退货寄回去的运费自己出的，12 元", "CNY"), ("Added refund protection to the gig tickets for £6.50", "GBP"),
        ("Pagué 35 € contra reembolso al repartidor", "EUR"), ("Paguei 35 € contra reembolso ao estafeta", "EUR"),
        ("Bought travel insurance with refund cover, £18", "GBP"),
    ])
    func descriptorStripAloneNeverConfirms(_ text: String, _ home: String) {
        let route = AssistantRouterRules.decide(utterance: text)
        #expect(route == .unclear || route == .verb(.edit))
        if LedgerSentenceRules.refusal(for: text) == nil {
            #expect(!LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: home).canConfirm)
        }
    }

    @Test("U-1（P-b）：付款动词前是封闭的本人话题（活动词 / 用户分类 / …费…票 /「(我)在 + 一段」/「用 + 卡」）⇒ 照记用户说的数（隐藏回归 H1、失败表行 40 / 43）")
    func closedTopicEvidencePaysAsMe() {
        let cases: [(text: String, home: String, categories: [String], amount: Double)] = [
            ("在星巴克花了 32", "CNY", [], 32), ("我在星巴克花了 32", "CNY", [], 32), ("午饭花了 30", "CNY", [], 30),
            ("打车花了 25", "CNY", [], 25), ("停车费付了 50", "CNY", [], 50), ("电影票花了 80", "CNY", [], 80),
            ("在全家买了水 5 块", "CNY", [], 5), ("咖啡付了 27", "CNY", [], 27), ("我在星巴克买了25元咖啡", "CNY", [], 25),
            ("在公司楼下花了 30", "CNY", [], 30), ("在星巴克买咖啡花了 32", "CNY", [], 32), ("在楼下便利店花了 12", "CNY", [], 12),
            ("在家点外卖花了 50", "CNY", [], 50), ("用健身卡付了 80", "CNY", [], 80), ("用微信付了 30", "CNY", [], 30),
            ("我用支付宝付了 45", "CNY", [], 45), ("在健身房用健身卡付了 80", "CNY", [], 80), ("餐饮花了 50", "CNY", ["餐饮"], 50),
            ("lunch paid £12", "GBP", [], 12), ("coffee paid £3.20", "GBP", [], 3.2), ("Groceries paid £45", "GBP", ["Groceries"], 45),
            ("taxi pagué 12 €", "EUR", [], 12),
        ]
        for c in cases {
            #expect(!LedgerSentenceRules.thirdPartyPaymentNeedsClarification(c.text, categories: c.categories), "\(c.text)")
            let d = LedgerSentenceRules.resolve(utterance: c.text, raw: [:], categories: c.categories, homeCurrency: c.home)
            #expect(d.amount == c.amount, "\(c.text)")
            #expect(d.canConfirm, "\(c.text)")
        }
    }

    @Test("U-1：生名字、角色 / 亲属 / 代词、带人称的支付工具、像人的分类名、会自己付钱的话题 ⇒ 照旧问一句", arguments: [
        ("小王付了 27", "CNY", [String]()), ("我在外面小王花了 30", "CNY", []), ("在超市王芳花了 25", "CNY", []),
        ("在外面张伟花了 30", "CNY", []), ("在星巴克张伟买咖啡花了 32", "CNY", []), ("同事付了 27", "CNY", []), ("他付了 27", "CNY", []),
        ("午饭小王付了 27", "CNY", []), ("用他的卡付了 80", "CNY", []), ("用老婆的卡付了 300", "CNY", []), ("小王用健身卡付了 80", "CNY", []),
        ("在星巴克给小王买了咖啡 32", "CNY", []), ("孩子学费付了 5000", "CNY", []), ("保险付了 2000", "CNY", []), ("私教花了 300", "CNY", []),
        ("孩子花了 200", "CNY", ["孩子"]), ("麦当劳花了 35", "CNY", []), ("付了 80，是 AA 的，小王请客", "CNY", []),
        ("付了 80，是我和小王 AA 的", "CNY", []),
        ("sofa paid 1.234 €", "EUR", []), ("My flatmate paid her share £20", "GBP", []), ("Uber paid £12", "GBP", []),
        ("Amazon paid £30", "GBP", []), ("Kids paid £20", "GBP", ["Kids"]),
    ])
    func thirdPartyAndUnprovenPayersStillAsk(_ text: String, _ home: String, _ categories: [String]) {
        #expect(LedgerSentenceRules.thirdPartyPaymentNeedsClarification(text, categories: categories))
        let d = LedgerSentenceRules.resolve(utterance: text, raw: [:], categories: categories, homeCurrency: home)
        #expect(d.amount == nil)
        #expect(!d.canConfirm)
    }

    @Test("行 45（付款人那一半）：「付了 80，是 AA 的」——「是」后面是分摊说法，不是付款人")
    func aaTailIsNotAPayer() {
        let d = LedgerSentenceRules.resolve(utterance: "昨天用健身卡付了 80，是 AA 的，报税要用，备注：私教王老师",
                                            raw: ["merchant": "健身卡"], categories: ["餐饮", "交通"], currencies: ["GBP", "EUR", "CNY"],
                                            accounts: ["健身卡", "Gym card"], homeCurrency: "GBP")
        #expect(d.amount == 80)
        #expect(d.day == .daysAgo(1))
        #expect(d.accountName == "健身卡")
        #expect(d.shared)
        #expect(d.taxRelevant)
        #expect(d.note == "私教王老师")
        #expect(!LedgerSentenceRules.thirdPartyPaymentNeedsClarification("付了 80，是 AA 的"))
    }

    @Test("行 43 / 45（分诊 B2）：价钱前面的「一节课」是次数、不是每节课的价钱；「每 / 每一节课」与价钱后面的「一节课」照旧问")
    func oneLessonBeforeThePriceIsTheCount() {
        let d = LedgerSentenceRules.resolve(utterance: "昨天用健身卡付了一节课 80，是 AA 的，报税要用，备注：私教王老师",
                                            raw: ["merchant": "健身卡"], categories: ["餐饮", "交通"], currencies: ["GBP", "EUR", "CNY"],
                                            accounts: ["健身卡", "Gym card"], homeCurrency: "GBP")
        #expect(d.amount == 80)
        #expect(d.sessionCount == 1)
        #expect(d.shared)
        let card = LedgerSentenceRules.resolve(utterance: "用健身卡付了一节课 80", raw: ["merchant": "健身卡"],
                                               accounts: ["健身卡", "Gym card"], homeCurrency: "GBP")
        #expect(card.amount == 80)
        #expect(card.accountName == "健身卡")
        let headline = LedgerSentenceRules.resolve(utterance: "上了一节课 200", raw: [:], homeCurrency: "GBP")
        #expect(headline.amount == 200)
        #expect(headline.sessionCount == 1)
        for text in ["每节课 79", "每一节课 80", "家教 200 一节课"] {
            let quote = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "CNY")
            #expect(quote.amount == nil, "\(text)")
            #expect(!quote.canConfirm, "\(text)")
        }
    }
}

@Suite("v29 进账安全网：可确认草稿遇到进账线索只问一句，支出照记；收入族四条回归")
struct AssistantV29MoneyInGuardTests {

    @Test("进账线索 ⇒ 只问一句：v27 落成可确认草稿的六语句子（验证者对抗句 / 盲写 dev E / 同族自写）", arguments: [
        // 英文：reimbursed me / landed on my card / got my £45 from / sent me the £40 / payout / deposit's back / 手滑的 refnd
        ("Ryanair reimbursed me £45", "GBP"), ("£45 from Ryanair landed on my card this morning", "GBP"),
        ("finally got my £45 from Ryanair", "GBP"), ("Jake finally sent me the £40 he owed me for the gig tickets", "GBP"),
        ("insurance payout for the cracked phone screen landed, £135", "GBP"), ("deposit's back from the letting agent, £950", "GBP"),
        ("refnd from asos came thru £32.99", "GBP"), ("Thames Water compensated us £60 for the outage", "GBP"),
        // 中文：赔了我 / 回到我账户 / 打回我卡上 / 返现 / 找了我 / 还了我
        ("保险赔了我 200 块", "CNY"), ("押金 500 块已经回到我账户了", "CNY"), ("航空公司把 800 块打回我卡上了", "CNY"),
        ("信用卡返现18.6元，已经到账", "CNY"), ("收银员找了我 5 块零钱", "CNY"), ("老李只还了我100，剩下的还欠着", "CNY"),
        // 法文：de nouveau sur mon compte / m'a reversé / m'a indemnisé / m'a été rendue / m'a fait un avoir / Vendu
        ("Les 40 € sont de nouveau sur mon compte", "EUR"), ("Air France m'a reversé 120 €", "EUR"),
        ("L'assurance m'a indemnisé de 200 €", "EUR"), ("La caution de l'appart m'a enfin été rendue, 850 €", "EUR"),
        ("Decathlon m'a fait un avoir de 19,90 €", "EUR"), ("Vendu ma veste sur Vinted, 40 €", "EUR"),
        // 德文：auf meiner Karte gelandet / ist zurück / X € zurück / verkauft / hat mir … geschickt
        ("Die 34,99 € sind auf meiner Karte gelandet", "EUR"), ("Kaution für die alte Wohnung ist zurück, 1200 €", "EUR"),
        ("Pfandbon eingelöst, 3,25 € zurück", "EUR"), ("Altes Handy auf Kleinanzeigen verkauft, 160 €", "EUR"),
        ("Lena hat mir 22,50 € über PayPal für ihren Anteil an der Pizza geschickt", "EUR"),
        // 西文：otra vez en mi cuenta / me ha compensado / retrocedido el cargo / Reintegro … : / tengo de vuelta
        ("Los 30 € ya están otra vez en mi cuenta", "EUR"), ("Iberia me ha compensado con 120 €", "EUR"),
        ("El banco me ha retrocedido el cargo de 39,90 €", "EUR"), ("Reintegro de gastos de viaje: 245,80 €", "EUR"),
        ("Ya tengo de vuelta los 29,99 € del abrigo de Zara", "EUR"),
        // 葡文：outra vez na conta / ressarcido / entraram outra vez / tenho de volta / 手滑的 reembolço
        ("Os 30 € já estão outra vez na conta", "EUR"), ("Fui ressarcido em 40 € pela TAP", "EUR"),
        ("Os 15,99 € da Fnac entraram outra vez na conta", "EUR"), ("Tenho de volta os 30 € do bilhete do concerto cancelado", "EUR"),
        ("reembolço da cp recebido 22,60", "EUR"),
    ])
    func moneyInCueAsks(_ text: String, _ home: String) {
        #expect(LedgerSentenceRules.refusal(for: text) == nil)
        #expect(LedgerSentenceRules.moneyInNeedsClarification(text))
        let d = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: home)
        #expect(d.amount == nil)
        #expect(d.amountToken == nil)
        #expect(!d.canConfirm)
        // 合并 v28 / v29 时（2026-10-31）：门 A 的还钱句（「Jake finally sent me the £40 he owed me…」「老李只还了我100，剩下的还欠着」）
        //   先被 v28 的门 A 形状送去改动词（v28 读者 `AssistantV28EntryCommandTests.doorARepaymentsLandOnEdit` 钉着同两句）——
        //   安全网只管记账那一跳（`vetoedConfigLanding` 的 log ⇒ unclear），⛔ 不动路由先验，v29 README 原话「门 A 还款照旧落改动词」。
        //   两种落点都不起草稿（上面三行钉着）。
        if ["Jake finally sent me the £40 he owed me for the gig tickets", "老李只还了我100，剩下的还欠着"].contains(text) {
            #expect(AssistantRouterRules.decide(utterance: text) == .verb(.edit))
        } else {
            #expect(AssistantRouterRules.decide(utterance: text) == .unclear)
        }
    }

    @Test("支出照记：往外走的钱、信用卡、回程票、付出去的押金、came back with … 与退货邮费（六语，安全网⛔ 出手）")
    func genuineSpendsStayConfirmable() {
        let cases: [(String, Double, String)] = [
            // 往外寄 / 退给别人（验证者对抗句 b 族）
            ("Me and Tom sent £45 back to the seller", 45, "GBP"), ("My wife and I sent the £45 back to the landlord", 45, "GBP"),
            ("We and the neighbours put £30 back on the meter", 30, "GBP"), ("我和小李把 45 块退给卖家了", 45, "CNY"),
            ("Ma femme et moi avons renvoyé 45 € au vendeur", 45, "EUR"), ("Meine Frau und ich haben dem Verkäufer 45 € zurückgeschickt", 45, "EUR"),
            ("Mi mujer y yo le devolvimos 45 € al vendedor", 45, "EUR"), ("Eu e a Ana devolvemos 45 € ao vendedor", 45, "EUR"),
            // 信用卡 / 返现卡（credit 只认动词）
            ("got charged the £36 annual fee on my cashback credit card", 36, "GBP"), ("返现信用卡扣了200年费", 200, "CNY"),
            ("Mit der Kreditkarte beim Italiener bezahlt, 48 €", 48, "EUR"), ("Pagado con tarjeta de crédito en el Mercadona, 58,30 €", 58.3, "EUR"),
            ("Paguei 64 € com o cartão de crédito no Continente", 64, "EUR"), ("Paid £45 with my credit card at Boots", 45, "GBP"),
            // 回程 / 往返票
            ("bought a return ticket to Leeds, £38.50", 38.5, "GBP"), ("Billet aller-retour Paris-Lille, 58 €", 58, "EUR"),
            ("Rückfahrkarte nach Hamburg gekauft, 64,80 €", 64.8, "EUR"), ("Billete de ida y vuelta a Sevilla, 64 €", 64, "EUR"),
            ("Bilhete de ida e volta para o Porto, 46,80 €", 46.8, "EUR"), ("订了返程机票，1180", 1180, "CNY"),
            // 付出去的押金（refundable / non-refundable 是形容词）
            ("Paid a £400 holding deposit on the new flat", 400, "GBP"), ("Paid a £150 non-refundable deposit for the venue", 150, "GBP"),
            ("J'ai versé 300 € de caution pour la location du camion", 300, "EUR"), ("Kaution für die neue Wohnung gezahlt: 1500 €", 1500, "EUR"),
            // 回来的不是钱
            ("J'ai payé les frais de dossier de 50 €, le dossier est revenu incomplet", 50, "EUR"),
            ("Pagué la tasa de 30 €, la carta volvió devuelta", 30, "EUR"), ("Paguei a taxa de 30 €, a carta voltou para trás", 30, "EUR"),
            // 退货邮费 / 刷卡付的 / 礼券
            ("paid £5.60 return postage to send the jeans back", 5.6, "GBP"), ("Paguei os portes de devolução da encomenda, 3,99 €", 3.99, "EUR"),
            ("Porto für die Rücksendung bezahlt, 4,99 €", 4.99, "EUR"), ("£50 went on my card at Tesco", 50, "GBP"),
            ("Gutschein für Mama bei Thalia gekauft, 25 €", 25, "EUR"), ("Taxi de vuelta a casa, 18,50 €", 18.5, "EUR"),
            ("Fui dar uma volta de barco no Tejo, 25 €", 25, "EUR"), ("got 2 back massages at the spa, £80", 80, "GBP"),
        ]
        for (text, amount, home) in cases {
            #expect(LedgerSentenceRules.refusal(for: text) == nil, "\(text)")
            #expect(!LedgerSentenceRules.moneyInNeedsClarification(text), "\(text)")
            let d = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: home)
            #expect(d.amount == amount, "\(text)")
            #expect(d.currency == home, "\(text)")
            #expect(d.canConfirm, "\(text)")
            #expect(AssistantRouterRules.decide(utterance: text) == .verb(.log), "\(text)")
        }
    }

    @Test("v27 的两句误拒改回草稿：came back with … / came back to bite 是惯用语，回来的不是那笔钱", arguments: [
        ("paid the £40 parking charge, it came back with a penalty notice", 40.0),
        ("paid the £25 entry fee and it came back to bite me", 25.0),
    ])
    func cameBackIdiomsDraftAgain(_ text: String, _ amount: Double) {
        #expect(LedgerSentenceRules.refusal(for: text) == nil)
        let d = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP")
        #expect(d.amount == amount)
        #expect(d.canConfirm)
        #expect(AssistantRouterRules.decide(utterance: text) == .verb(.log))
    }

    @Test("已有的退款拒绝一个不动：安全网只在记账那一跳本来不拒时出手（题面四句、with interest、冲正）", arguments: [
        "Ryanair sent £45 back", "John Lewis put £30 back on my card", "the £60 deposit is back in my account",
        "paid the £60 deposit, it came back", "paid the £60 deposit, it came back with interest", "the £30 charge was reversed",
        "Uber refunded me £12", "Mir wurden 12,50 € gutgeschrieben, weil Rewe doppelt abgebucht hatte",
    ])
    func refusalsStayRefusals(_ text: String) {
        #expect(LedgerSentenceRules.refusal(for: text) == .refund)
        #expect(!LedgerSentenceRules.moneyInNeedsClarification(text))
        #expect(AssistantRouterRules.decide(utterance: text) == .verb(.log))
    }

    @Test("收入名词单独成句 + 下一个单元只有金额与「到了」⇒ 收入拒绝；钱那个单元是一笔消费 ⇒ ⛔ 拒")
    func incomeHeaderBeforeMoneyIsIncome() {
        for text in ["payday! 2800 landed", "Salary! £2,100 in", "Zahltag! 2400 € eingegangen", "Nómina: 1850 € han llegado"] {
            #expect(LedgerSentenceRules.refusal(for: text) == .income, "\(text)")
        }
        #expect(LedgerSentenceRules.refusal(for: "Payday! Treated myself to a £50 dinner") == nil)
        #expect(LedgerSentenceRules.refusal(for: "lent Tom 50, back on payday") != .income)
    }

    @Test("收入小句里的日号才在候选数里算一个；惯用语 paid a visit / a compliment 只会撤掉付款主体的问句；账单前的数整个吃完再看")
    func incomeClauseDatesAndPaidIdiomsStayNarrow() {
        // 日号在「付给我」那个单元里、钱在另一个单元里 ⇒ 两个候选、问一句（B097 r7 同族，碑在 `incomeClauseDateCount`）。
        for text in ["Me pagaron el día 25 y pagué la factura de la luz, 60 €", "On m'a payé le 25 et j'ai réglé la facture d'eau, 40 €"] {
            let d = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "EUR")
            #expect(d.amount == nil, "\(text)")
            #expect(LedgerSentenceRules.unsupported(d) == .multipleAmounts, "\(text)")
        }
        // 别的日期一个不数（这几句在生产里先被拒成 unsupportedDate；草稿层与 v27 同）。
        let otherDates: [(String, Double)] = [("café 17 € el día 4", 17), ("Argos 29.99, 7 Aug", 29.99), ("Kaffee 17 € am 27.", 17)]
        for (text, amount) in otherDates {
            let d = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "EUR")
            #expect(d.amount == amount, "\(text)")
            #expect(d.amountCandidateCount == 1, "\(text)")
        }
        // 惯用语剪掉之后两道付款主体闸只会少问：「I was paid a compliment and bought …」剪完是「I was   and bought …」，⛔ 因此新添一个问句。
        let idioms: [(String, Double)] = [
            ("I was paid a compliment and bought myself a £15 cake", 15), ("I was paid 3 compliments by the chef and left a £5 tip", 5),
            ("I was paid 2 visits by the bailiffs and had to pay £300", 300),
        ]
        for (text, amount) in idioms {
            #expect(LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "GBP").amount == amount, "\(text)")
        }
        // 账单词前的数占有式吃完：「收到 1260 的账单」⛔ 是进账线索（回溯吃半个数时会在 0 上放行）。
        #expect(!LedgerSentenceRules.moneyInNeedsClarification("收到 1260 的账单"))
        #expect(LedgerSentenceRules.moneyInNeedsClarification("收到 1260"))
    }

    @Test("进账线索的每一条正则都编得过（编不过会在 compactMap 里静默掉队）")
    func moneyInCuePatternsAllCompile() {
        #expect(LedgerSentenceRules.moneyInCueRegexes.count == LedgerSentenceRules.moneyInCuePatterns.count)
        #expect(!LedgerSentenceRules.moneyInCuePatterns.isEmpty)
    }
}


@Suite("v28.1 封闭证据后的生名字、币种陷阱、「别人付的」说法、单数 / 手误 / 客气的删改指令")
struct AssistantV28_1PayerCurrencyCommandTests {

    @Test("B1：封闭的本人证据后面跟着不带标记的全名才到付款动词 ⇒ 问一句（v27 一律问，v28 记成可确认支出）", arguments: [
        "在家王芳花了 30", "在家张伟花了 30", "打车王芳花了 30", "打车王芳付了 30", "打车张伟花了 45", "吃饭王芳花了 80",
        "看电影王芳花了 80", "买菜王芳花了 60", "打车费王芳付了 30", "在机场刘洋付了 58", "在食堂陈静付了 18", "在家欧阳娜娜花了 30",
        "买退烧药王芳花了 32", "在家王芳订了个衣柜，花了 3000", "在店里王芳花了 30", "王芳我付了 30",
    ])
    func closedTopicFollowedByABareNameAsks(_ text: String) {
        #expect(LedgerSentenceRules.thirdPartyPaymentNeedsClarification(text))
        let d = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "CNY")
        #expect(d.amount == nil)
        #expect(!d.canConfirm)
    }

    @Test("B1 的对照：封闭证据直接接付款动词（或只隔着金额 / 本人 / 封闭的下一段）照记原数")
    func closedTopicStillPaysAsMe() {
        let cases: [(String, Double)] = [
            ("午饭花了 30", 30), ("打车花了 25", 25), ("在星巴克花了 32", 32), ("停车费付了 50", 50), ("电影票花了 80", 80),
            ("我在星巴克买了25元咖啡", 25), ("打车 38 花了", 38), ("买菜和水果花了 50", 50), ("打车回家用了 46", 46),
            ("打车去美术馆花了 40", 40), ("买两斤黄瓜花了 8", 8), ("在家乐福花了 200", 200), ("在欧派订了个衣柜，花了 3000", 3000),
            ("午饭我付了 30", 30), ("给自己买了本书 45", 45), ("在周大福买了金镯子 3000", 3000), ("在欧莱雅专柜花了 300", 300),
        ]
        for (text, amount) in cases {
            #expect(!LedgerSentenceRules.thirdPartyPaymentNeedsClarification(text), "\(text)")
            let d = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "CNY")
            #expect(d.amount == amount, "\(text)")
            #expect(d.canConfirm, "\(text)")
        }
    }

    @Test("B2：店名里的「欧」不是欧元；金额自己贴着「块 / 元」就是主币种；贴着数的外币照旧")
    func brandEuroIsNotACurrency() {
        let cases: [(String, String)] = [
            ("在欧尚花了 200", "CNY"), ("在欧舒丹买了护手霜 98", "CNY"), ("在欧尚花了 200 块", "CNY"), ("在 Yen Sushi 吃了 200 块", "CNY"),
            ("在 Lidl 买了 20 欧的东西", "EUR"), ("在 Lidl 买菜 24 欧", "EUR"), ("在欧洲花了 2000", "EUR"), ("在 Pret 花了 4 镑", "GBP"),
            ("拉面 1200 日元", "JPY"), ("港币 200 的晚饭", "HKD"), ("买了本书 25 美元", "USD"),
        ]
        for (text, currency) in cases {
            let d = LedgerSentenceRules.resolve(utterance: text, raw: [:], currencies: ["GBP", "CNY", "EUR", "USD"], homeCurrency: "CNY")
            #expect(d.currency == currency, "\(text)")
        }
        let detectable = LedgerSentenceRules.detectableCurrencies(["GBP", "CNY", "EUR", "USD"])
        #expect(LedgerSentenceRules.currencyPrior("在欧尚花了 200 块", from: detectable) == nil)
        #expect(LedgerSentenceRules.currencyPrior("花了 20 欧", from: detectable) == "EUR")
        #expect(LedgerSentenceRules.currencyPrior("欧元 20", from: detectable) == "EUR")
    }

    @Test("旧写入族：付款人是角色 / 代词 / 名字 / 单位，位置任意（买单 / 出了 / 买的 / was on X / X covered it / hat … gezahlt / m'a invité …）⇒ 不可确认", arguments: [
        ("在餐厅朋友买单了 300", "CNY"), ("电影票她买的，90", "CNY"), ("打车王芳花的 30", "CNY"), ("打车钱王芳出了 30", "CNY"),
        ("老公入手一双跑鞋 599", "CNY"), ("同事帮我买咖啡 28", "CNY"), ("公司报销的打车费 60", "CNY"),
        ("lunch was on my boss, £25", "GBP"), ("parking fee, dad covered it, £6", "GBP"), ("dinner was on Tom, £30", "GBP"),
        ("my friend got lunch, £12", "GBP"), ("beim Bäcker hat meine Mutter 6 € gezahlt", "EUR"), ("Mittagessen Jonas hat 14 € gezahlt", "EUR"),
        ("Paul m'a invité au resto, 30 €", "EUR"), ("Tom hat mich zum Essen eingeladen, 30 €", "EUR"), ("mi hermano me invitó a cenar, 30 €", "EUR"),
        ("o Pedro convidou-me para jantar, 30 €", "EUR"),
    ])
    func thirdPartyPayerConstructionsNeverConfirm(_ text: String, _ home: String) {
        #expect(LedgerSentenceRules.thirdPartyPaymentNeedsClarification(text))
        #expect(!LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: home).canConfirm)
    }

    @Test("旧写入族的对照：本人买单 / 本人出的 / 指示词 + 东西 / 伴同的人 / on me / on my card / 星期 ⇒ 照记原数")
    func ownPayerConstructionsKeepTheirAmount() {
        let cases: [(String, String, Double)] = [
            ("我买单了 300", "CNY", 300), ("买单了 300", "CNY", 300), ("超市买的 30", "CNY", 30), ("车费我出了 30", "CNY", 30),
            ("这个保温杯买的55块平摊一下", "CNY", 55), ("帮朋友垫了 80 块门票，只记我自己付的", "CNY", 80), ("跟室友分摊房租 3000", "CNY", 3000),
            ("AA 的，和同学点了烧烤外卖 120", "CNY", 120), ("lunch was on me, £25", "GBP", 25), ("it was on my card, £25", "GBP", 25),
            ("lunch was on Monday, £25", "GBP", 25), ("I covered it, £20", "GBP", 20), ("got lunch, £12", "GBP", 12), ("Ich habe 6 € gezahlt", "EUR", 6),
        ]
        for (text, home, amount) in cases {
            #expect(!LedgerSentenceRules.thirdPartyPaymentNeedsClarification(text), "\(text)")
            let d = LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: home)
            #expect(d.amount == amount, "\(text)")
            #expect(d.canConfirm, "\(text)")
        }
        // 动词前只有一个绝对日期（那一句另有日期拒绝）⇒ 不是付款人（冻结 L3 p01-zh-06 的读法与 v28 逐字节相同）。
        #expect(!LedgerSentenceRules.thirdPartyPaymentNeedsClarification("28号买的书 59"))
    }

    @Test("中文单数「那条 / 这条 / 刚记的」与客气的「麻烦 / 帮我 / 一下」删改指令落改动词，删账落 deleteOne", arguments: [
        "麻烦帮我把 20 块那条删一下", "帮我把 20 块那条删一下", "把 20 块那条删一下", "把 20 块那条删了", "麻烦把 20 块那笔删一下",
        "帮我删一下 20 块那条", "请帮我删掉 20 块那条", "20 块那条帮我删一下", "把刚才 20 块那条删一下", "那条 20 块的删一下",
        "帮我把 20 块那条去掉", "把那条 20 块的删了", "把这条 20 块的删掉", "把刚记的 20 块删了", "删出 35 那比",
    ])
    func zhSingularAndPoliteDeletesRouteToEdit(_ text: String) {
        #expect(AssistantRouterRules.decide(utterance: text) == .verb(.edit))
        #expect(EntryEditRules.actionPrior(text) == .deleteOne)
    }

    @Test("手误、客气框架、动名词、宾语作主语的删改指令落改动词（⛔ 不再是一张同额草稿）", arguments: [
        "pls remvoe the 9 quid one", "supprimme la dépense de 12 €", "apgaa a despesa de 20 €", "deleet the £12 coffee", "remoev the £12 coffee",
        "vorra el gasto de 35 €", "would you mind deleting the £12 coffee", "i need you to delete the £12 coffee",
        "je voudrais que tu supprimes la dépense de 12 €", "supprimez s'il vous plaît la dépense de 12 €", "quería borrar el gasto de 35 €",
        "take off the £12 coffee", "the £12 coffee needs deleting", "the £12 coffee should go", "麻烦帮我把 20 块那条改成 25", "把 20 块的改成 25 块",
    ])
    func typoAndPoliteCommandsRouteToEdit(_ text: String) {
        #expect(AssistantRouterRules.decide(utterance: text) == .verb(.edit))
    }

    @Test("客气的问句形状照旧问一句（⛔ 不是草稿）；离删改动词只差一步的真词⛔ 不扶正")
    func politeQuestionsAskAndRealWordsStay() {
        for text in ["¿me borras el gasto de 35 €?", "você pode apagar a despesa de 20 €?", "could you please remove the £12 coffee?"] {
            #expect(AssistantRouterRules.decide(utterance: text) == .unclear, "\(text)")
        }
        for text in ["quite a lunch £12", "remote control £12", "barra de pan 2 €", "charge the £12 to my card", "range hood £120"] {
            #expect(AssistantRouterRules.entryCommand(text) == nil, "\(text)")
        }
    }

    @Test("回指的「那是记错了 / 那是个错误」（六语，含验证 dev g-de-03）⇒ 草稿不可确认；句中「por error」这类状语照记")
    func mistakenEntryNeverConfirms() {
        let mistaken: [(String, String)] = [
            ("Ich habe 18 € für den Rückerstattungsschutz bezahlt, das war ein Versehen", "EUR"), ("Paid £18 for the gym, that was a mistake", "GBP"),
            ("Pagué 18 € en el gimnasio, fue un error", "EUR"), ("Paguei 18 € no ginásio, foi engano", "EUR"),
            ("J'ai payé 18 € au resto, c'était une erreur", "EUR"), ("健身房付了 18 块，记错了", "CNY"),
        ]
        for (text, home) in mistaken {
            #expect(!LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: home).canConfirm, "\(text)")
        }
        let own = LedgerSentenceRules.resolve(utterance: "Compré la talla equivocada por error, 30 €", raw: [:], homeCurrency: "EUR")
        #expect(own.amount == 30)
        #expect(own.canConfirm)
    }

    @Test("门 A：「转回给我了」也是人把钱转回来 ⇒ 改动词（修前是一张可确认的支出草稿）")
    func transferredBackToMeIsDoorA() {
        #expect(AssistantRouterRules.decide(utterance: "小李把上次的 100 转回给我了") == .verb(.edit))
    }
}

/// v30（2026-10-31，主会话指派 NF-v28.1-1）：中文「X 给(了)我 N」是钱进来的 —— 与英文「gave me £20」、四语「m'a donné / hat mir … gegeben /
/// me dio / deu-me」同一个落点（收入拒绝），⛔ 永远不是一张可确认的支出草稿（v26 起是同额支出草稿；v29 的进账安全网把它压成过「问一句」）。
/// 反向护栏：门 A 还钱落改动词、退款拒退款、借进来的钱问一句、找零与「我给别人」「给别人买 / 转」都⛔ 被读成收入。
/// 另钉主会话 2026-10-31 的裁定：「公司报销的机票 1200 块」问一句（公开 dev `ls-zh-claim-gongsi` 的语料期望不改，口径同裁定 361）。
/// 句子全是 v30 自写（⛔ 没有取自任何 held-out 或验证单元的语料）。
@Suite("v30 中文「X 给了我 N」拒收入；门 A / 退款 / 借入 / 找零 / 钱出去照旧")
struct AssistantV30ZhGiveMeIncomeTests {

    /// 记账那一跳先查 `refusal(for:)`、拒了就不起草稿（与 v29 `refusalsStayRefusals`、收入族那几条读者同一个口径）。
    @Test("中文「X 给(了)我 / 给我了 / 补给我 + 数」⇒ 收入拒绝", arguments: [
        "小李给了我 100", "保险公司给了我 90 块", "给了我 90 块", "爸爸给我了 300", "小李给我 100", "公司补给我 200",
        "航班取消，航空公司给了我 300 块", "姥姥给了我两百块", "客户今天给了我 1500",
    ])
    func zhGiveMeIsIncome(_ text: String) {
        #expect(LedgerSentenceRules.refusal(for: text) == .income, "\(text)")
    }

    @Test("同族的「转给我 / 给我转了 / 打给我」与五语对照句照旧拒收入", arguments: [
        "小李转给我 100", "小李给我转了 100", "妈妈打给我 500",
        "Tom gave me £20", "Paul m'a donné 20 €", "Tom hat mir 20 € gegeben", "mi madre me dio 50 €", "o Pedro deu-me 20 €",
    ])
    func siblingFormsAndFiveLanguagesStayIncome(_ text: String) {
        #expect(LedgerSentenceRules.refusal(for: text) == .income, "\(text)")
    }

    @Test("反向护栏：门 A 还钱落改动词；退款拒退款；借进来的钱、找零⛔ 拒收入")
    func repaymentRefundLoanAndChangeKeepTheirLandings() {
        #expect(AssistantRouterRules.decide(utterance: "老王把欠我的 300 还了") == .verb(.edit))
        #expect(LedgerSentenceRules.refusal(for: "淘宝退了我 50") == .refund)
        for text in ["小王借给我 200 块", "收银员找给我 20 块"] {
            #expect(LedgerSentenceRules.refusal(for: text) != .income, "\(text)")
            #expect(!LedgerSentenceRules.resolve(utterance: text, raw: [:], homeCurrency: "CNY").canConfirm, "\(text)")
        }
    }

    @Test("反向护栏：「我给别人 / 给别人买 / 给别人转」是钱出去 ⇒ ⛔ 被拒（落点照现有付款人规则）", arguments: [
        "给小李买了生日蛋糕 200", "给妈妈转了 500", "给了司机 50 小费", "我给了小李 100", "给房东转了 2600 房租", "给我妈买了药 80",
        "服务员给了我 100 的发票",
    ])
    func outgoingPaymentsAreNotRefused(_ text: String) {
        #expect(LedgerSentenceRules.refusal(for: text) == nil, "\(text)")
    }

    @Test("主会话 2026-10-31：「公司报销的机票 1200 块」问一句（报销档，金额不落）")
    func companyReimbursedFlightAsks() {
        let d = LedgerSentenceRules.resolve(utterance: "公司报销的机票 1200 块", raw: [:], homeCurrency: "CNY")
        #expect(d.kind == .reimbursable)
        #expect(d.amount == nil)
        #expect(!d.canConfirm)
    }
}
