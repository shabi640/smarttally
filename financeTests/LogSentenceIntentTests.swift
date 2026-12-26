//
//  LogSentenceIntentTests.swift
//  financeTests
//
//  「一句话记账」这条系统通道上，用户能看到的**全部文字**的契约。
//
//  为什么这几句话值得单测（判据与 `LogWalletTransactionReceiptTests` 逐字同源）：
//  在快捷指令 / Siri 里，确认框上那份摘要就是用户核对的**全部**依据 —— 屏幕上没有
//  第二个地方能发现它读错了。三条「说错了就是骗人」的分叉：
//    ① **缺的那几格必须写出来**。一份只印「星巴克 · £4.50」的摘要读起来像「全都对了」，
//       而商户可能压根没抽出来（保存下去就是一笔无名账）。
//    ② **没说日期就得写「你没说日期」**。一笔记错日期的账在列表里长得完全正常，
//       却会从账单周期口径的合计里整条消失。
//    ③ **拒绝话术必须点名做不到的是哪一件事**（有路可指时再说那件事在哪儿做），
//       ⛔ 不是一句「我帮不上」、⛔ 不拟人（2026-09-28 起与助手页那一份逐字同一句）。
//
//  ⛔ **零 `import FoundationModels`**（三处碑文明令，五门要求 0 skipped）——
//     模型那一跳不在这里测，它在 `scripts/ailab` 的 P9。
//  ⚠️ 这些函数刻意做成**吃标量的纯静态函数**（`lang` / `now` / `calendar` 全可注入），
//     所以整个文件不起容器、不碰 `UserDefaults.standard`（Swift Testing 默认并行跑）。
//

import Testing
import Foundation
@testable import finance

private var londonCalendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/London")!
    return calendar
}

/// 2026-08-18 星期二正午。
private let now = londonCalendar.date(
    from: DateComponents(year: 2026, month: 8, day: 18, hour: 12))!

private func draft(merchant: String? = "Starbucks",
                   amount: Double? = 4.5,
                   currency: String = "GBP",
                   day: LedgerSentenceDay = .today,
                   daySaid: Bool = false,
                   category: String? = "Dining") -> LedgerSentenceDraft {
    LedgerSentenceDraft(merchant: merchant, amount: amount, amountToken: nil,
                        amountCandidateCount: amount == nil ? 0 : 1,
                        currency: currency, day: day, daySaid: daySaid, category: category)
}

// MARK: - ① / ② 确认框摘要

@Suite("一句话记账 Intent · 确认摘要")
struct LogSentenceSummaryTests {

    @Test("四行摘要：商户 / 金额 / 分类 / 日期都在")
    func summaryCarriesEveryField() {
        for lang in ["zh-Hans", "en"] {
            let text = LogSentenceIntent.summaryText(draft(), lang: lang,
                                                     now: now, calendar: londonCalendar)
            #expect(text.contains("Starbucks"), "\(lang): \(text)")
            #expect(text.contains("🏠") && text.contains("💰")
                    && text.contains("🏷️") && text.contains("📅"), "\(lang): \(text)")
        }
    }

    /// 1.1 文案补充小表文98 / 文99：确认框上 AA、报税那两行用这一版的叫法（贴纸），不再用 1.0 的「共享」「报税时要用」。
    @Test("说了 AA / 报税 → 摘要上印的是「贴「AA」」「贴「税」」")
    func stickerLinesUseTheCurrentNames() {
        var told = draft()
        told.shared = true
        told.taxRelevant = true
        let zh = LogSentenceIntent.summaryText(told, lang: "zh-Hans", now: now, calendar: londonCalendar)
        #expect(zh.contains("👥 贴「AA」"), "\(zh)")
        #expect(zh.contains("🧾 贴「税」"), "\(zh)")
        let en = LogSentenceIntent.summaryText(told, lang: "en", now: now, calendar: londonCalendar)
        #expect(en.contains("👥 Split sticker"), "\(en)")
        #expect(en.contains("🧾 Tax sticker"), "\(en)")
        // 没说就一个字都不印（宪章①）。
        let quiet = LogSentenceIntent.summaryText(draft(), lang: "zh-Hans", now: now, calendar: londonCalendar)
        #expect(!quiet.contains("👥") && !quiet.contains("🧾"), "\(quiet)")
    }

    /// 文92：句子是在查账、改账时，快捷指令只指一条路——App 里的掌柜。
    @Test("查账改账的话 → 指到 App 里的掌柜")
    func assistantOnlyPointsAtTheKeeper() {
        let zh = LogSentenceIntent.assistantOnlyText("zh-Hans")
        #expect(zh.contains("掌柜"), "\(zh)")
        #expect(!zh.contains("记账助手"), "\(zh)")
        let en = LogSentenceIntent.assistantOnlyText("en")
        #expect(en.contains("Keeper"), "\(en)")
        #expect(!en.lowercased().contains("assistant"), "\(en)")
    }

    /// ⭐ ② 没说日期就必须写出来。
    @Test("没说日期 → 摘要上写着「你没说日期」")
    func unsaidDateIsDisclosed() {
        let quiet = LogSentenceIntent.summaryText(draft(daySaid: false), lang: "zh-Hans",
                                                  now: now, calendar: londonCalendar)
        #expect(quiet.contains("没说日期"))
        let told = LogSentenceIntent.summaryText(draft(day: .daysAgo(1), daySaid: true),
                                                 lang: "zh-Hans", now: now, calendar: londonCalendar)
        #expect(!told.contains("没说日期"))

        let quietEN = LogSentenceIntent.summaryText(draft(daySaid: false), lang: "en",
                                                    now: now, calendar: londonCalendar)
        #expect(quietEN.lowercased().contains("didn’t say a date")
                || quietEN.lowercased().contains("didn't say a date"), "\(quietEN)")
    }

    /// ⭐ ① 缺的那几格必须写出来。
    @Test("没读到商户 → 摘要上说出来，⛔ 不假装读到了")
    func missingMerchantIsDisclosed() {
        let text = LogSentenceIntent.summaryText(draft(merchant: nil), lang: "zh-Hans",
                                                 now: now, calendar: londonCalendar)
        #expect(text.contains("没读到商户"))
        #expect(text.contains("未知商户"))
    }

    @Test("没定分类 → 说的是「按你的规则归类」，⛔ 不编一个分类名")
    func missingCategoryFallsBackHonestly() {
        let text = LogSentenceIntent.summaryText(draft(category: nil), lang: "zh-Hans",
                                                 now: now, calendar: londonCalendar)
        #expect(text.contains("按你的规则归类"))
    }

    /// ⚠️ 相对日期在摘要上必须已经**算成一个真日期** —— 「昨天」两个字对不上账。
    @Test("相对日期渲染成真正的那一天")
    func relativeDayRendersAsARealDate() {
        let text = LogSentenceIntent.summaryText(draft(day: .daysAgo(1), daySaid: true),
                                                 lang: "en", now: now, calendar: londonCalendar)
        #expect(text.contains("17"), "\(text)")     // 2026-08-17
    }
}

// MARK: - ③ 拒绝话术

@Suite("一句话记账 Intent · 拒绝话术")
struct LogSentenceRefusalTests {

    /// ⭐ 每一档都得**点名那件做不到的事**，⛔ 不是一句含糊的「我帮不上」。
    ///
    /// 2026-09-28 UI 简化第三轮：话术缩成「限制事实 + 下一步」之后，原来那条「字数 > 20，太短多半是含糊的拒绝」的下限不再成立。
    /// ⇒ 改成逐档核对**点名的那个词**：短不是毛病，没点名才是。（1.1 文案补充小表文93–文97 把这五句换成指向这一版真有的去处，
    ///    点名的词不变，这条没动。）
    /// ⚠️ `switch` 刻意穷举：以后加一档拒绝，这里编不过，逼着人写下新那一档点名的是什么。
    /// ⭐ 同一轮顺带钉住规格 v2 那条「⛔ 不拟人」：一句拒绝里不许出现第一人称
    ///   （被删掉的正是「我不敢挑一个记」「我只记花出去的钱」这一族）。
    @Test("每一档都点名做不到的那件事，⛔ 不拟人、没有一句「我帮不上」")
    func everyRefusalNamesTheThing() {
        for refusal in LedgerSentenceRefusal.allCases {
            let named: (zh: String, en: String)
            switch refusal {
            case .futureDate:      named = ("未来", "future")
            case .unsupportedDate: named = ("日期", "date")
            case .multipleAmounts: named = ("金额", "amount")
            case .refund:          named = ("退款", "refund")
            case .recurringEntry:  named = ("重复", "recurring")
            case .income:          named = ("收入", "income")
            }
            for (lang, word) in [("zh-Hans", named.zh), ("en", named.en)] {
                let text = LogSentenceIntent.refusalText(refusal, lang: lang)
                #expect(!text.isEmpty, "\(refusal) \(lang)")
                #expect(text.lowercased().contains(word), "\(refusal) \(lang): \(text)")
                #expect(!text.contains("帮不上"), "\(refusal) \(lang): \(text)")
                #expect(!text.lowercased().contains("can’t help with"), "\(refusal) \(lang): \(text)")
                #expect(!text.contains("我"), "\(refusal) \(lang): \(text)")
                #expect(text.range(of: #"\bI\b"#, options: .regularExpression) == nil,
                        "\(refusal) \(lang): \(text)")
            }
        }
    }

    /// ⭐ 退款那一档必须指到退款真正的去处（本仓「方向不许猜」的落地形态）。
    /// 1.1：退款是小票页上的一张贴纸（贴上金额翻成绿色 +），话术指路靠的是那张贴纸
    /// **自己的名字**（「退款」）加上**它在哪儿**（小票页）。两样缺一样都不算指到了。
    @Test("退款那一档指路到小票页的「退款」贴纸")
    func refundPointsAtTheSticker() {
        let zh = LogSentenceIntent.refusalText(.refund, lang: "zh-Hans")
        #expect(zh.contains("「退款」"), "\(zh)")
        #expect(zh.contains("小票页"), "\(zh)")
        let en = LogSentenceIntent.refusalText(.refund, lang: "en")
        #expect(en.contains("\"Refund\""), "\(en)")   // L() 英文直引号
        #expect(en.lowercased().contains("receipt page"), "\(en)")
    }

    /// ⭐ 重复的账那一档指路到设置里的固定账单（那是这件事真正该做的地方；这一版只有每月一种）。
    @Test("重复的账那一档指路到「设置 · 固定账单」")
    func recurringPointsAtFixedBills() {
        let zh = LogSentenceIntent.refusalText(.recurringEntry, lang: "zh-Hans")
        #expect(zh.contains("固定账单"), "\(zh)")
        #expect(zh.contains("只按月"), "\(zh)")
        let en = LogSentenceIntent.refusalText(.recurringEntry, lang: "en")
        #expect(en.lowercased().contains("fixed bills"), "\(en)")
        #expect(en.lowercased().contains("monthly only"), "\(en)")
    }
}
