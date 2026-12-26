// ⚠️ 纯搬运（P0-A，2026-11-09）：整份搬自 `finance/Services/SaveInsight.swift`（那个路径在删除清单里）。
// 它是纯 Foundation 的「保存后偶尔多说一句账本事实」引擎，今天**只**给极速记账三条 intent 的回执用
// （`LogSentenceIntent` / `SmartLedgerImageIntent` / `LogWalletTransactionIntent`），外加
// `TransactionManager.saveInsightFact / milestoneFact` 取数。极速记账链路整条保留（用户决策 #3），
// 删了它回执就少一句，所以整份保留，代码一个字节没改。
//
// 文件名: SaveInsight.swift
//
// 保存洞察引擎 —— 「记完那 0.3 秒」里偶尔多说的那一句账本事实。
//
// **纯 Foundation**:零 SwiftUI、零 SwiftData、零网络(与 CurrencyConversion.swift 同款地位)。
// 概率闸门、事实挑选、双语文案全部是纯函数 —— 每一条判定都必须能在无容器的单测里钉死。
// 取数(SwiftData fetch)在 `TransactionManager.saveInsightFact` 里,谓词压库侧。
//
// 为什么它可以存在于「界面极简不解释」的 App 里(哲学交代,别删):
// 洞察行是**账本事实**(计数/合计),与概览卡当年常驻的「38 笔 · 比上月 +€120」同一语法家族 ——
// 无建议动词、无因果解释、无评价形容词;它不解释 App,它回显用户自己。
// ⚠️ 2026-09-28 订正:账单页那行洞察(保存后浮 5 秒)2026-09-28 UI 简化第三轮删了(推翻裁定 21 / 152),
//    概览卡上的「· 38 笔」2026-09-23 就删了。这个引擎今天只给三条 intent 的回执用
//    (`LogSentenceIntent` / `SmartLedgerImageIntent` / `LogWalletTransactionIntent`)。
// ⛔ 文案红线:模板里永远不许出现「该 / 超 / 太 / 建议」这类评价词。
// ⛔ 币种红线:金额类事实(月最大 / 周对比)严格圈定在刚存那笔的币种内,
//    零汇率依赖、绝不折算(「不合并币种」是仓库地基,见 TransactionManager「概览统计」段);
//    金额格式化走 `MoneyFormatter.string` 跟设备地区,不套 appLocale
//    (Localization.swift 明令:appLocale 只管日期;2026-10-18 U84 之前是裸 `.formatted(.currency(code:))`)。
//
// 「约 1/3」的实现顺序(调用方义务):先 `rolls(seed:)` —— 2/3 的保存零 fetch 直接沉默;
// 过闸再 `saveInsightFact` 取数挑事实;挑不出就什么都不显示(有效出现率略低于 1/3,符合「约」)。

import Foundation

/// SplitMix64 —— 标准六行实现(Steele et al. 2014,Java `SplittableRandom` 同款常数)。
///
/// 用它而不是系统 RNG:洞察闸门要求**同种子永远同结果**(重绘不闪变、
/// 快捷指令与 App 两侧对同一笔账判定一致、单测可钉具体值),系统 RNG 做不到;
/// 而 SplitMix64 对**连续整数种子**的输出仍然近似均匀
/// (本机实证:30,000 个连续毫秒种子 `% 3` 命中率 0.3329,见 SaveInsightTests)。
struct SplitMix64: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

enum SaveInsight {

    /// 行快照 —— 把 @Model 解耦,核心逻辑不碰 SwiftData,可以在无容器的单测里跑。
    struct Row: Equatable {
        let merchant: String
        let category: String
        let currency: String
        let amount: Double
        let date: Date
    }

    /// 账本事实。前三类走 `pick` 的挑选优先级(稀有度序):largest > categoryWeek > nthVisit;
    /// `milestone` 不进 `pick` —— 它由 `TransactionManager.milestoneFact` 单独产出,
    /// **绕过 1/3 闸门**(调用方顺序固定为 `milestoneFact ?? (rolls ? saveInsightFact : nil)`,
    /// 契约 §1:一辈子只有五次的事实不该被 2/3 的概率吃掉)。
    enum Fact: Equatable {
        /// 本月第 n 次同一家店(n ≥ 2;同桶口径 = `TransactionManager.merchantBuckets`)。
        /// `merchant` 存**刚存那笔的原始拼写** —— 回显用户自己写的名字,不是归一化键。
        case nthVisitThisMonth(merchant: String, n: Int)
        /// 本周该分类(同币种)正支出合计 > 上周。两个金额都带上 —— 文案把对照如实摆出来。
        case categoryWeek(category: String, currency: String, thisWeek: Double, lastWeek: Double)
        /// 交易所在月、同币种正支出里的最大一笔(严格大于其余每一笔,并列不算)。
        case largestThisMonth(amount: Double, currency: String)
        /// 全账本恰好第 n 笔(n ∈ `milestones`)。计数事实,与金额/币种/退款无关 ——
        /// 「第 100 笔账」数的是记账动作本身。
        case milestone(n: Int)
    }

    /// 里程碑档位(契约 §1:n ∈ {100, 500, 1000, 5000, 10000})。
    /// `milestoneFact` 与单测共用这一份 —— 档位表只许有一处。
    static let milestones: Set<Int> = [100, 500, 1000, 5000, 10000]

    // MARK: - 确定性 1/3 闸门

    /// 种子经 SplitMix64 搅拌一步后 `% chance == 0`。纯函数、同种子永远同答案。
    ///
    /// 为什么要先搅拌:毫秒时间戳的低位不均匀(保存动作有节律),直接取模会偏;
    /// SplitMix64 的雪崩效应把相邻种子打散成近似均匀的 64 位输出。
    static func rolls(seed: UInt64, chance: UInt64 = 3) -> Bool {
        guard chance > 0 else { return false }   // `% 0` 会 trap;0 概率就按「永不出」处理
        var rng = SplitMix64(state: seed)
        return rng.next() % chance == 0
    }

    /// 种子 = `createdAt` 的毫秒时间戳。
    ///
    /// 为什么锚 createdAt 而不是注入 RNG:同一笔账的判定**永久幂等**
    /// (重进列表不闪变、intent 与 App 对同一笔判定一致),对用户仍不可预期(毫秒位),
    /// 对测试是纯函数,生产零全局随机状态。
    static func seed(for createdAt: Date) -> UInt64 {
        UInt64(bitPattern: Int64((createdAt.timeIntervalSince1970 * 1000).rounded()))
    }

    // MARK: - 事实挑选(纯函数)

    /// 从月行 + 周窗行里挑一条**站得住**的事实;挑不出返回 nil(那就什么都不显示)。
    ///
    /// 前提(调用方义务,`saveInsightFact` 保证):
    /// · `monthRows` = 交易**所在月**的全部行,含刚存这笔;
    /// · `weekWindowRows` = [上周初, 本周末) 内与 saved 同分类同币种的正支出行(含这笔);
    ///   saved 不在当前自然周时传空即可。
    /// 万一上游漏了 saved,三条判据都只会**少算**(n 偏小 / 最大一笔不成立 / 本周合计偏小)——
    /// 失败方向永远是「少说一句」,不是「说错一句」。
    ///
    /// 诚实规则(照抄 AnalysisView.baseline 的语义:参照集不成立就不编对比):
    /// · 退款(amount ≤ 0)恒 nil —— 纠错/回款不是消费时刻;
    /// · 上周没有该分类该币种的账 → 不出周对比(拿 0 当参照是编故事);
    /// · 月最大并列 → 不出(「最大」变半真);全月同币种只有这一笔 → 也不出(空场的第一名);
    /// · `"Uncategorized"` / 空分类不出周对比(哨兵值不是用户的话);
    /// · 空商户(归一化后为空)不出第 n 次。
    static func pick(saved: Row, monthRows: [Row], weekWindowRows: [Row],
                     calendar: Calendar, now: Date) -> Fact? {
        guard saved.amount > 0 else { return nil }
        if let fact = largestFact(saved: saved, monthRows: monthRows) { return fact }
        if let fact = categoryWeekFact(saved: saved, weekWindowRows: weekWindowRows,
                                       calendar: calendar, now: now) { return fact }
        if let fact = nthVisitFact(saved: saved, monthRows: monthRows) { return fact }
        return nil
    }

    /// 月最大:同币种正支出 ≥ 2 笔,且 saved **严格大于其余每一笔**。
    /// `monthRows` 含 saved 自己,所以判据写成「金额 ≥ saved 的行恰好一行」——
    /// 出现并列(别的行也 ≥)或上游漏了 saved(0 行)都自然不成立,方向安全。
    private static func largestFact(saved: Row, monthRows: [Row]) -> Fact? {
        let sameCurrency = monthRows.filter { $0.amount > 0 && $0.currency == saved.currency }
        guard sameCurrency.count >= 2,
              sameCurrency.filter({ $0.amount >= saved.amount }).count == 1 else { return nil }
        return .largestThisMonth(amount: saved.amount, currency: saved.currency)
    }

    /// 分类周对比:saved.date 在**当前自然周**内(周界 = `dateInterval(of: .weekOfYear)`,
    /// locale 决定周起始日),上周同分类同币种正支出 > 0,本周合计(含这笔)> 上周。
    private static func categoryWeekFact(saved: Row, weekWindowRows: [Row],
                                         calendar: Calendar, now: Date) -> Fact? {
        let trimmed = saved.category.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, saved.category != "Uncategorized" else { return nil }
        guard let thisWeek = calendar.dateInterval(of: .weekOfYear, for: now),
              // 不用 `DateInterval.contains`:它含右端点,会把下周一 00:00 算进本周。
              saved.date >= thisWeek.start, saved.date < thisWeek.end,
              let lastWeekStart = calendar.date(byAdding: .weekOfYear, value: -1,
                                                to: thisWeek.start)
        else { return nil }
        let relevant = weekWindowRows.filter {
            $0.amount > 0 && $0.category == saved.category && $0.currency == saved.currency
        }
        // ⭐ 两个合计都走**显示基准**（`Σ round(aᵢ)`，2026-08-15 轮 18 修 §7-42）：
        // 这两个数会**同时印在同一句话里**（「餐饮 · 本周 £24,25（上周 £20,00）」），
        // 而当年印它们的 `.formatted(.currency)` 默认取整是**半偶**(2026-10-18 U84 起改走 `MoneyFormatter`)、与全 App 的
        // `.toNearestOrAwayFromZero` 不同 —— 裸 `reduce` 出来的和交给它渲染，
        // 是这个仓库里最后两个「显示前不取整」的出口之一。
        // ⚠️ 顺带把判据也钉在显示值上：`thisWeekSum > lastWeek` 现在比较的是**印出来的那两个数**，
        // 于是「本周比上周多」这句话不可能配上两个相等的金额（宪章⑨）。
        // ⚠️ 对合法输入零行为变化（金额已在最小单位上时 `round` 是恒等映射）。
        // spending-basis: 这一层收到的行已经由 `TransactionManager.saveInsightFact` 筛过（那边碑上写着分工）。
        let lastWeek = MoneyRounding.displaySum(
            relevant.filter { $0.date >= lastWeekStart && $0.date < thisWeek.start }.map(\.amount),
            times: 1, to: saved.currency)
        let thisWeekSum = MoneyRounding.displaySum(
            relevant.filter { $0.date >= thisWeek.start && $0.date < thisWeek.end }.map(\.amount),
            times: 1, to: saved.currency)
        guard lastWeek > 0, thisWeekSum > lastWeek else { return nil }
        return .categoryWeek(category: saved.category, currency: saved.currency,
                             thisWeek: thisWeekSum, lastWeek: lastWeek)
    }

    /// 本月第 n 次:同桶口径**必须**委托 `TransactionManager.merchantBuckets`
    /// (词边界前缀合并),否则 `amazon.co.uk` / `Amazon` 数成两家。
    /// n = 交易所在月、同桶、**正支出**笔数(含这笔),n ≥ 2 才开口。
    private static func nthVisitFact(saved: Row, monthRows: [Row]) -> Fact? {
        let buckets = TransactionManager.merchantBuckets(monthRows.map(\.merchant) + [saved.merchant])
        guard let mine = buckets[saved.merchant] else { return nil }   // 归一化后为空的商户不进桶
        let n = monthRows.filter { $0.amount > 0 && buckets[$0.merchant] == mine }.count
        guard n >= 2 else { return nil }
        return .nthVisitThisMonth(merchant: saved.merchant, n: n)
    }

    // MARK: - 文案(双语就地写)

    /// 事实 → 一句话。
    ///
    /// 「本月 / 月名」诚实分叉:交易月 == 当前自然月才说「本月」——
    /// 跳月补记 7 月的账时说「本月第 4 次」是假话,那时说「7月第 4 次」/ "… in July"。
    /// 周对比不需要分叉:`pick` 只在 saved.date 落在当前自然周时放行,「本周/上周」恒为真。
    /// 金额 `MoneyFormatter.string` 跟设备地区;英文序数走 NumberFormatter(.ordinal)
    /// (1st/2nd/3rd/11th 全对 —— 手写 st/nd/rd 会在 11–13 翻车);
    /// 月名走 `monthName(_:calendar:lang:)`:中文「7月」、英文「July」、法语「juillet」……
    ///
    /// ⭐ 月名两侧**必须是同一个表达式**(而不是「中文侧算 monthZH、英文侧算 monthEN」)。
    ///   `L()` 渲染 fr/de/es/pt 时,译文模板里的 `%@` 是用**中文侧**捕获的实参回填的 ——
    ///   中文侧塞一个「7月」进去,法语用户就会读到 `Plus élevé en 7月`,而中英两档全对、
    ///   机检与单测都看不见。这条纪律由 `check-translations.py` 第 6 条断言钉住。
    static func text(_ fact: Fact, txDate: Date, lang: String, now: Date, calendar: Calendar) -> String {
        let sameMonth = calendar.isDate(txDate, equalTo: now, toGranularity: .month)
        switch fact {
        case .nthVisitThisMonth(let merchant, let n):
            if sameMonth {
                return L("\(merchant) · 本月第 \(n) 次",
                         "\(merchant) · \(ordinalEN(n)) time this month", lang)
            }
            let month = monthName(txDate, calendar: calendar, lang: lang)
            return L("\(merchant) · \(month)第 \(n) 次",
                     "\(merchant) · \(ordinalEN(n)) time in \(month)", lang)
        case .categoryWeek(let category, let currency, let thisWeek, let lastWeek):
            let x = MoneyFormatter.string(thisWeek, code: currency)
            let y = MoneyFormatter.string(lastWeek, code: currency)
            return L("\(category) · 本周 \(x)(上周 \(y))",
                     "\(category) · \(x) this week (\(y) last week)", lang)
        case .largestThisMonth:
            // 刻意不带金额:这句话紧跟在刚保存的那笔之后,金额用户此刻正看着 ——
            // 再念一遍是噪音(契约 §2-6 的模板基调也没有金额位)。
            if sameMonth { return L("本月最大一笔", "Largest this month", lang) }
            let month = monthName(txDate, calendar: calendar, lang: lang)
            return L("\(month)最大一笔", "Largest in \(month)", lang)
        case .milestone(let n):
            // 事实句,无感叹号无表扬(契约 §1)。不用「本月/月名」分叉 —— 计数与月份无关。
            // n 直接插值(「100」/「10000」):套 .number 格式化会跟设备地区出 "10,000",
            // 而这句话的中文语境里裸数字更贴近「第 N 笔」的既有模板(「本月第 4 次」同款)。
            return L("这是第 \(n) 笔账", "Entry #\(n)", lang)
        }
    }

    /// 英文序数(4 → "4th")。固定 en_US:序数后缀是语言规则、与地区无关,固定住保证可测。
    ///
    /// ⚠️ 2026-08-14 去掉 `private`:周期账模板行的「每月 31 日 / Monthly on the 31st」
    /// 要的是同一件事(`RecurringTemplatesView.scheduleRuleText`)。**别在那边再写一个** ——
    /// 两份 NumberFormatter 迟早在 locale 上漂开(这一份钉死 en_US 正是为了不漂),
    /// 而「4th」和「4nd」这种错只有英文用户看得见。
    static func ordinalEN(_ n: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .ordinal
        formatter.locale = Locale(identifier: "en_US")
        return formatter.string(from: NSNumber(value: n)) ?? "\(n)th"
    }

    /// 月名 —— **语言无关的那一个**:中文「7月」(与全 App「\(月)月」模板同款)、
    /// 其余语言走 `appLocale(lang)` 的系统月名(en July / fr juillet / de Juli /
    /// es julio / pt julho,本机 swiftc 6.3.3 实测)。
    ///
    /// 判据是「**是不是中文**」而不是「是不是英文」:写成 `lang == "en"` 时
    /// 法/德/西/葡会掉进中文分支,一个法国用户会读到「7月」。
    ///
    /// ⛔ 别改用 `ReviewView.monthLabel(_:lang:)`:那个内部取 `Calendar.current`,
    ///   而这里必须用**传进来的** `calendar`(`SaveInsightTests` 用的是钉死的
    ///   `pinnedCalendar`,取当前日历会让测试跟着开发机漂)。
    private static func monthName(_ date: Date, calendar: Calendar, lang: String) -> String {
        let isChinese = lang.hasPrefix("zh")
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = isChinese ? Locale(identifier: "zh-Hans") : appLocale(lang)
        formatter.dateFormat = isChinese ? "M月" : "MMMM"
        return formatter.string(from: date)
    }
}
