//
//  LogWalletTransactionReceiptTests.swift
//  financeTests
//
//  钱包自动化回执的两道**诚实分叉**与四行摘要格式。
//
//  为什么这两句话值得单测：这条路是全 App 唯一静默直接入库的记账路径，
//  回执 dialog 是用户在自动化那头能看到的**全部**反馈。两道分叉都是
//  「说错了就是骗人」的那种：
//    ① 幂等命中 ≠ 已保存 —— 第二次刷卡被 60 秒窗吃掉时报「已保存」，
//       用户以为记上了，账本里其实只有一笔；
//    ② 交易日期落在非当前月时要点名月份 —— 账进的是交易日期那个月，
//       而用户的概览多半停在本月，不点名就是「我的钱找不到了」
//       （`RecurringDueSheet.completionText` 同一条解药，那边也有对应测试）。
//
//  `receiptPrefix` / `receiptBody` 刻意抽成**吃标量的纯静态函数**（不吃 @Model、
//  不碰 SwiftData、`lang` / `now` / `calendar` 全部可注入），所以这一整个文件
//  不起容器、不改任何进程级全局 —— 语言靠参数传，不去动 `appLanguage`
//  那个 UserDefaults 键（Swift Testing 默认并行跑，改全局会串台）。
//
//  ⭐ **第 ③ 段（2026-08-31）是回执开关的门控**（`receiptText`，同一条约定：
//  `defaults` 也可注入）。它一样不碰 `UserDefaults.standard` —— 每条用例自建一个
//  一次性 suite，同 `CapabilityRegistryTests.makeDefaults` 的姿势。
//

import Testing
import Foundation
@testable import finance

/// 固定时区正午，避免任何时区把日期推到前后一天。
private func day(_ y: Int, _ m: Int, _ d: Int) -> Date {
    Calendar.current.date(from: DateComponents(year: y, month: m, day: d, hour: 12))!
}

// MARK: - ① 幂等命中 ≠ 已保存

struct WalletReceiptDuplicateBranchTests {

    private let now = day(2026, 8, 12)

    @Test("幂等命中：说的是「刚记过、没有重复记」，绝不是「已保存」")
    func duplicateNeverClaimsItSaved() {
        for lang in ["zh-Hans", "en"] {
            let prefix = LogWalletTransactionIntent.receiptPrefix(
                wasDuplicate: true, txDate: now, now: now, calendar: .current, lang: lang)
            #expect(!prefix.contains("已保存"), "\(lang): \(prefix)")
            #expect(!prefix.lowercased().contains("saved"), "\(lang): \(prefix)")
        }
    }

    @Test("真保存：中文说「已保存」、英文说 Saved")
    func savedBranchSaysSaved() {
        #expect(LogWalletTransactionIntent.receiptPrefix(
            wasDuplicate: false, txDate: now, now: now, lang: "zh-Hans").contains("已保存"))
        #expect(LogWalletTransactionIntent.receiptPrefix(
            wasDuplicate: false, txDate: now, now: now, lang: "en").contains("Saved"))
    }

    @Test("幂等分叉赢过跨月分叉：没存进去的东西不许报「进了七月的账本」")
    func duplicateWinsOverTheMonthBranch() {
        // 幂等命中时**什么都没写进去**，这时候点名月份等于凭空描述一笔不存在的入账。
        let july = day(2026, 7, 3)
        let prefix = LogWalletTransactionIntent.receiptPrefix(
            wasDuplicate: true, txDate: july, now: now, lang: "zh-Hans")
        #expect(!prefix.contains(RecurringDueSheet.monthLabel(july, "zh-Hans", now: now)),
                "幂等分支不该点名月份：\(prefix)")
    }
}

// MARK: - ② 跨月要点名月份

struct WalletReceiptMonthBranchTests {

    private let now = day(2026, 8, 12)

    @Test("交易日期落在本月：不点名月份（零噪音，本月是默认视角）")
    func sameMonthStaysQuiet() {
        for lang in ["zh-Hans", "en"] {
            let sameMonth = day(2026, 8, 1)
            let prefix = LogWalletTransactionIntent.receiptPrefix(
                wasDuplicate: false, txDate: sameMonth, now: now, lang: lang)
            #expect(!prefix.contains(RecurringDueSheet.monthLabel(sameMonth, lang, now: now)),
                    "\(lang): 本月不该被点名 —— \(prefix)")
        }
    }

    @Test("交易日期落在上个月：点名那个月，用的是 monthLabel 的唯一实现")
    func previousMonthIsNamed() {
        let july = day(2026, 7, 28)
        for lang in ["zh-Hans", "en"] {
            let prefix = LogWalletTransactionIntent.receiptPrefix(
                wasDuplicate: false, txDate: july, now: now, lang: lang)
            #expect(prefix.contains(RecurringDueSheet.monthLabel(july, lang, now: now)),
                    "\(lang): 跨月必须点名 —— \(prefix)")
        }
    }

    @Test("跨年那笔：月名自动带上年份（monthLabel 的口径，别在这里手写第二份）")
    func previousYearCarriesTheYear() {
        let lastDecember = day(2025, 12, 24)
        let label = RecurringDueSheet.monthLabel(lastDecember, "en", now: now)
        #expect(label.contains("2025"), "跨年的月名本身就该带年份：\(label)")
        let prefix = LogWalletTransactionIntent.receiptPrefix(
            wasDuplicate: false, txDate: lastDecember, now: now, lang: "en")
        #expect(prefix.contains(label))
    }

    @Test("同月不同年不算「本月」—— 判据必须比到年，不能只比月")
    func sameMonthNumberDifferentYearIsStillCrossMonth() {
        // `calendar.isDate(_:equalTo:toGranularity:.month)` 是连年一起比的；
        // 换成只比 month 分量，2025-08 的旧账会被当成本月静默不点名。
        let augustLastYear = day(2025, 8, 12)
        let prefix = LogWalletTransactionIntent.receiptPrefix(
            wasDuplicate: false, txDate: augustLastYear, now: now, lang: "en")
        #expect(prefix.contains(RecurringDueSheet.monthLabel(augustLastYear, "en", now: now)))
        #expect(prefix.contains("2025"))
    }
}

// MARK: - 四行摘要

struct WalletReceiptBodyTests {

    private let txDate = day(2026, 8, 12)

    @Test("四行、这个顺序：商户 / 币种+金额 / 分类 / 日期")
    func fourLinesInContractOrder() {
        let body = LogWalletTransactionIntent.receiptBody(
            merchant: "Tesco", currency: "GBP", amount: 6.22,
            category: "日用", date: txDate, lang: "zh-Hans")
        let lines = body.split(separator: "\n", omittingEmptySubsequences: false)
        #expect(lines.count == 4, "四行摘要必须恰好四行：\(body)")
        #expect(lines[0].hasPrefix("🏠"))
        #expect(lines[1].hasPrefix("💰"))
        #expect(lines[2].hasPrefix("🏷️"))
        #expect(lines[3].hasPrefix("📅"))
        #expect(lines[0].contains("Tesco"))
        // Same shared formatter as the confirmation and saved card; keep the transaction currency.
        #expect(String(lines[1]) == "💰 " + MoneyFormatter.string(6.22, code: "GBP"))
    }

    @Test("空商户 → 显示层兜底「未知商户」，两种语言各一句")
    func emptyMerchantFallsBackInDisplayOnly() {
        // 库里存的仍是空串（⛔ 不落 "Unknown" 哨兵）—— 兜底只发生在这一层。
        let zh = LogWalletTransactionIntent.receiptBody(
            merchant: "", currency: "GBP", amount: 4, category: "Uncategorized",
            date: txDate, lang: "zh-Hans")
        #expect(zh.contains("未知商户"))
        let en = LogWalletTransactionIntent.receiptBody(
            merchant: "", currency: "GBP", amount: 4, category: "Uncategorized",
            date: txDate, lang: "en")
        #expect(en.contains("Unknown merchant"))
    }

    @Test("分类走 ShopNaming.displayName(canonical:)：1.0 哨兵 Uncategorized 在 v7 中文里是「其他」")
    func categoryUsesTheSharedDisplayName() {
        let zh = LogWalletTransactionIntent.receiptBody(
            merchant: "Costa", currency: "GBP", amount: 2.5, category: "Uncategorized",
            date: txDate, lang: "zh-Hans")
        #expect(zh.contains("🏷️ " + ShopNaming.displayName(canonical: "Uncategorized", lang: "zh-Hans")))
        #expect(zh.contains("🏷️ 其他"))
        #expect(!zh.contains("🏷️ Uncategorized"), "裸的 Uncategorized 不该出现在中文回执里")
    }

    @Test("日期跟 App 语言走（appLocale），不跟设备地区")
    func dateFollowsTheAppLanguage() {
        // 裸 .formatted() 的默认 locale 是设备语言 —— 界面切成中文、这一行还是英文。
        let expected = txDate.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted)
            .locale(appLocale("zh-Hans")))
        let zh = LogWalletTransactionIntent.receiptBody(
            merchant: "Costa", currency: "GBP", amount: 2.5, category: "日用",
            date: txDate, lang: "zh-Hans")
        #expect(zh.contains(expected), "日期串应是 \(expected)：\(zh)")
    }

    @Test("负数（退款）原样显示，不被折成正数")
    func refundsKeepTheirSignInTheReceipt() {
        let body = LogWalletTransactionIntent.receiptBody(
            merchant: "Zara", currency: "EUR", amount: -19.9, category: "购物",
            date: txDate, lang: "en")
        #expect(body.contains(MoneyFormatter.string(-19.9, code: "EUR")))
        #expect(body.contains(MoneyFormatter.minusSign))
    }
}

// MARK: - ③ 回执开关（2026-08-31 真机轮用户拍板）

/// 「成功回执默认弹、可关」那颗开关的**全部代码侧判据**。
///
/// ⭐ 值得单测的是**门控本身**，不是文案：这条路上「说话」与「不说话」的分界线
/// 只有一处（`receiptText` 开头那道 guard），而它一旦漂移，两种坏法都很贵 ——
///   · 默认档漂成关：全体老用户升级之后刷卡再也没有回执，而没有任何东西会报警；
///   · 门控从成功族漏到失败族：解析失败/金额 0 被一起静音 = **把错误咽掉**，
///     用户以为记上了，账本里什么都没有（这正是文件头四条防线要挡的那件事）。
///
/// ⚠️ 全部走**注入的** suite（`isOn(_:)` / `receiptText(defaults:)` 都收得下），
/// ⛔ 一个字都不写 `UserDefaults.standard` —— Swift Testing 默认并行跑，
/// 改进程级全局会和别的用例串台（同本文件「语言靠参数传」那条纪律）。
struct WalletReceiptSwitchTests {

    private let txDate = day(2026, 8, 12)

    private func scratch(_ label: String = #function) -> UserDefaults {
        let suite = "WalletReceiptSwitchTests.\(label).\(UUID().uuidString)"
        UserDefaults.standard.removePersistentDomain(forName: suite)
        return UserDefaults(suiteName: suite)!
    }

    /// 固定的一笔（`now` 也钉在同月，免得跨月分叉掺进来）；`suffix` 恒 nil。
    private func receipt(_ defaults: UserDefaults, wasDuplicate: Bool = false) -> String? {
        LogWalletTransactionIntent.receiptText(
            wasDuplicate: wasDuplicate, merchant: "Tesco", currency: "GBP", amount: 6.22,
            category: "日用", date: txDate, suffix: { nil },
            now: txDate, calendar: .current, lang: "zh-Hans", defaults: defaults)
    }

    @Test("默认弹：这个键从没被设过时照旧有回执（⛔ 老用户升上来不许静默变哑）")
    func defaultsToSpeaking() {
        let defaults = scratch()
        #expect(defaults.object(forKey: WalletReceipt.storageKey) == nil, "前提：这个键还没写过")
        #expect(WalletReceipt.defaultOn)
        #expect(WalletReceipt.isOn(defaults))
        #expect(receipt(defaults) != nil)
    }

    @Test("开着：真保存那一支给出整段回执（首行 + 四行摘要）")
    func onGivesTheWholeReceipt() {
        let defaults = scratch()
        WalletReceipt.set(true, defaults)
        guard let text = receipt(defaults) else {
            Issue.record("开着的时候必须有回执"); return
        }
        #expect(text.contains("已保存"))
        #expect(text.contains("Tesco"))
        #expect(text.contains(MoneyFormatter.string(6.22, code: "GBP")))
    }

    @Test("关掉：真保存那一支返回 nil —— 成功，但一个字都不说")
    func offSilencesTheSavedBranch() {
        let defaults = scratch()
        WalletReceipt.set(false, defaults)
        #expect(!WalletReceipt.isOn(defaults))
        #expect(receipt(defaults) == nil)
    }

    @Test("关掉：幂等命中那一支**一起**静音（它属于「一切正常」族）")
    func offAlsoSilencesTheDuplicateBranch() {
        // ⭐ 这条钉的是一次裁定，不是一个实现细节：幂等命中什么事都没出
        //    （该在库里的那一笔就在库里），所以它随开关一起静音。
        //    ⛔ 别改成按「有没有新行」分 —— 那会让一个真刷了两次卡的人在静音档下
        //    听见半句话，而他正站在收银台前，恰恰是最不想被打扰的那个。
        let defaults = scratch()
        WalletReceipt.set(false, defaults)
        #expect(receipt(defaults, wasDuplicate: true) == nil)
    }

    @Test("开着：幂等命中照旧说「刚记过」（⛔ 开关不许把两道诚实分叉抹平）")
    func onKeepsTheDuplicateBranchHonest() {
        let defaults = scratch()
        WalletReceipt.set(true, defaults)
        guard let text = receipt(defaults, wasDuplicate: true) else {
            Issue.record("开着的时候幂等命中也要有回执"); return
        }
        #expect(text.contains("刚记过"))
        #expect(!text.contains("已保存"), "幂等命中永远不许报「已保存」")
    }

    @Test("⛔⛔ 失败路径不受开关影响：关掉之后解析失败/金额 0 照旧抛错")
    func failuresAlwaysSpeakUpNoMatterTheSwitch() {
        // 结构性理由：三条失败路都在 `perform()` 里 `throw` 出去了，**够不到**门控那一行。
        // 这里从 `makeDraft` 这一侧钉：开关拨到关，两族坏值照样抛 `LedgerIntentError`
        // ——「静音」和「把错误咽掉」中间只隔着几行代码，这条测试就是那道栏杆。
        let defaults = scratch()
        WalletReceipt.set(false, defaults)
        #expect(!WalletReceipt.isOn(defaults))
        for raw in ["", "   ", "Pending", "Visa card"] {
            #expect(throws: LedgerIntentError.self, "\(raw.debugDescription) 应照旧抛错") {
                _ = try LogWalletTransactionIntent.makeDraft(
                    amount: raw, merchant: "Tesco", card: nil, date: nil,
                    currency: nil, homeCurrency: "GBP")
            }
        }
        for raw in ["0", "0.00", "£0.00"] {
            #expect(throws: LedgerIntentError.self, "\(raw.debugDescription) 应照旧抛错") {
                _ = try LogWalletTransactionIntent.makeDraft(
                    amount: raw, merchant: "Tesco", card: nil, date: nil,
                    currency: nil, homeCurrency: "GBP")
            }
        }
    }

    @Test("唯一写入点：来回拨都读得回来，且只动自己那个键")
    func writesRoundTripThroughTheOnlyWriter() {
        let defaults = scratch()
        WalletReceipt.set(false, defaults)
        #expect(defaults.object(forKey: WalletReceipt.storageKey) != nil)
        #expect(!WalletReceipt.isOn(defaults))
        WalletReceipt.set(true, defaults)
        #expect(WalletReceipt.isOn(defaults))
        // 邻居一个都没被碰（这颗开关⛔ 不许顺手改显示偏好）。
        #expect(defaults.object(forKey: AmountPrivacy.storageKey) == nil)
        #expect(defaults.object(forKey: RowDensity.storageKey) == nil)
    }

    @Test("suffix 是闭包：静音档下它一次都不该被求值（那趟查询没有买主）")
    func mutedNeverEvaluatesTheInsightSuffix() {
        let defaults = scratch()
        WalletReceipt.set(false, defaults)
        // 计数用局部 var：`suffix` 这个形参是**非逃逸**的（函数类型形参默认如此），
        // 所以闭包改得动它 —— ⛔ 不必为一个计数器造一个类。
        var calls = 0
        let text = LogWalletTransactionIntent.receiptText(
            wasDuplicate: false, merchant: "Tesco", currency: "GBP", amount: 6.22,
            category: "日用", date: txDate,
            suffix: { calls += 1; return "tail" },
            now: txDate, calendar: .current, lang: "zh-Hans", defaults: defaults)
        #expect(text == nil)
        #expect(calls == 0, "静音档下 saveInsightFact 那趟查询不该发生")
        // 反面对照：开着的时候它**必须**被求值一次，尾巴才挂得上去。
        WalletReceipt.set(true, defaults)
        let spoken = LogWalletTransactionIntent.receiptText(
            wasDuplicate: false, merchant: "Tesco", currency: "GBP", amount: 6.22,
            category: "日用", date: txDate,
            suffix: { calls += 1; return "tail" },
            now: txDate, calendar: .current, lang: "zh-Hans", defaults: defaults)
        #expect(calls == 1)
        #expect(spoken?.hasSuffix("tail") == true)
    }
}
