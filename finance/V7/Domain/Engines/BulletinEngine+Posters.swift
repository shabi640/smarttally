//
//  BulletinEngine+Posters.swift
//  finance · v7 引擎 E4（告示）
//
//  题库（契约 §5.4 `templates`）与整块板的海报（09 屏）。文案一律从 09 屏源码（screens.html `09-board`）与英文词典
//  `i18n-en-1.js`「09 告示」那一段抄；英文用直引号（i18n.js：中日文字体里的弯引号排出来有空隙）。
//  词典里没有的几句（我补的）在注释里标「补」：「这周记满 5 天」整题、「+1 封 · 已盖」、「已经亮满」。
//

import Foundation
import SwiftData

/// 一道题的模板。
struct BulletinTemplate: Identifiable, Hashable, Sendable {
    /// 海报左上角：今日 / 本周 / 本月。
    enum Scope: String, Sendable {
        case today, week, month
    }

    /// 怎么上板：现算（不入表）/ 每周固定 / 每周轮换 / AI 出（模型可用才有）。
    enum Role: String, Sendable {
        case live, fixedWeekly, rotating, ai
    }

    let key: String
    let scope: Scope
    let role: Role
    /// 目标数；0 = 出题时按数据定（补店名：上一周有几张）。
    let goal: Int
    let titleZh: String
    let titleEn: String
    /// 说明（进度「5 / 7 · 」由海报拼在前面，这里不带）。
    let detailZh: String
    let detailEn: String

    var id: String { key }
}

/// 板上的一张海报（现算的三张 + 入表的题）。U3 直接画它。
struct BulletinPoster: Identifiable, Hashable {
    /// 入表的题 = 那一行的 id 字符串；现算的 = 题库键。
    var id: String
    /// 入表的题才有（撕掉要用）；现算的三张 nil。
    var taskID: UUID?
    var templateKey: String
    var scope: BulletinTemplate.Scope
    var isAI: Bool
    var isDone: Bool
    var progress: Int
    var goal: Int
    /// 进度条（0…1，数量的比例 —— 屏上不印百分比）；nil = 这张没有进度条（「收摊」那张）。
    var fraction: Double?
    var titleZh: String
    var titleEn: String
    var detailZh: String
    var detailEn: String
    var rewardZh: String
    var rewardEn: String
    var prizeZh: String
    var prizeEn: String

    var canTear: Bool { taskID != nil }

    func title(lang: String = AppLanguage.current) -> String { L(zh: titleZh, en: titleEn, lang) }
    func detail(lang: String = AppLanguage.current) -> String { L(zh: detailZh, en: detailEn, lang) }
    func reward(lang: String = AppLanguage.current) -> String { L(zh: rewardZh, en: rewardEn, lang) }
    func prize(lang: String = AppLanguage.current) -> String { L(zh: prizeZh, en: prizeEn, lang) }

    /// 左上角：今日 TODAY / 本周 WEEK / 本月 MONTH。
    func whenLabel(lang: String = AppLanguage.current) -> String {
        switch scope {
        case .today: return L("今日", "TODAY", lang)
        case .week: return L("本周", "WEEK", lang)
        case .month: return L("本月", "MONTH", lang)
        }
    }

    /// 右上角：DONE / 掌柜出题（AI 题）/ OPEN（kit.js `poster`）。
    func statusLabel(lang: String = AppLanguage.current) -> String {
        if isDone { return "DONE" }
        return isAI ? L("掌柜出题", "KEEPER'S PICK", lang) : "OPEN"
    }
}

extension BulletinEngine {

    // MARK: - 题库

    /// 题库（契约 §5.4）。周题只有「七天都收摊」固定，轮换池两道，AI 一道；现算的三张也列在这里（文案的唯一出处）。
    static let templates: [BulletinTemplate] = [
        BulletinTemplate(key: Key.todayLog, scope: .today, role: .live, goal: 1,
                         titleZh: "记今天的小票", titleEn: "Log today's receipts",
                         detailZh: "记了就算，花多少不管", detailEn: "logging counts, spending doesn't"),
        // 收摊大钮只在 22:00–24:00 亮（RULINGS F1-2）；字照稿图 0a10f38d 的 09（中文 screens.html、英文 i18n-en-7.js）。
        BulletinTemplate(key: Key.todayClose, scope: .today, role: .live, goal: 1,
                         titleZh: "收摊", titleEn: "Close up",
                         detailZh: "22:00–24:00 打日结单 · 没花钱也收",
                         detailEn: "22:00–24:00: day close · even on a no-spend day"),
        BulletinTemplate(key: Key.holdPower, scope: .month, role: .live, goal: 1,
                         titleZh: "守住本月电力", titleEn: "Hold this month's power",
                         detailZh: "设了电力才有这题", detailEn: "only if you set power"),
        BulletinTemplate(key: Key.closeAllWeek, scope: .week, role: .fixedWeekly, goal: 7,
                         titleZh: "七天都收摊", titleEn: "Close up all seven days",
                         detailZh: "补收的也算 · 周日结算", detailEn: "late closes count · settles Sunday"),
        BulletinTemplate(key: Key.noteReceipts, scope: .week, role: .rotating, goal: 10,
                         titleZh: "给 10 张小票写一句", titleEn: "Add a note to 10 receipts",
                         detailZh: "写了一句的小票以后好找", detailEn: "receipts with notes are easier to find"),
        // 补：契约题库例子「连续记 N 天」—— 改成不要求连续（UI-SPEC §3.3「几天没记，什么都不发生」、
        // 「连续收摊 N 天」不设奖），目标 5 天。词典里没有这一题，中英都是我写的。
        BulletinTemplate(key: Key.logDays, scope: .week, role: .rotating, goal: 5,
                         titleZh: "这周记满 5 天", titleEn: "Log on 5 days this week",
                         detailZh: "哪天都行，一张就算", detailEn: "any day, one receipt counts"),
        BulletinTemplate(key: Key.placeless, scope: .week, role: .ai, goal: 0,
                         titleZh: "补上没写店名的 # 张", titleEn: "Add the place to # receipts",
                         detailZh: "上周有 # 张小票只有金额，所以出这题",
                         detailEn: "last week # receipts had only an amount, hence this one"),
    ]

    static func template(_ key: String) -> BulletinTemplate? { templates.first { $0.key == key } }

    /// 「补上没写店名的 N 张」的题目与原句（N 填进去，英文分单复数）。
    static func placelessCopy(_ n: Int) -> (titleZh: String, titleEn: String, detailZh: String, detailEn: String) {
        let one = n == 1
        return ("补上没写店名的 \(n) 张",
                one ? "Add the place to 1 receipt" : "Add the place to \(n) receipts",
                "上周有 \(n) 张小票只有金额，所以出这题",
                one ? "last week 1 receipt had only an amount, hence this one"
                    : "last week \(n) receipts had only an amount, hence this one")
    }

    // MARK: - 板底一行与页眉

    /// 板底那一段（09 屏源码 `<div class="note">` 原句；英文照词典，# = 6）。
    /// ⚠️ UI-SPEC §3.5 / U3 简报写的是另一句短的（「告示只关于记账：记了、收摊了、写清楚了。花多少是你的生活…」），
    /// 简报要求从 09 屏抄，所以用屏上这句。
    static func boardNote(lang: String = AppLanguage.current) -> String {
        L("告示只关于记账，和你自己定的电力。奖品就两种：这个月的装饰亮一段（周题），和目录里的东西（章、封、满月攒到数）。街上只有 6 个位置，东西换着挂，不会越堆越多。不想做的撕掉就行，不扣章。",
          "The board is only about logging, plus the power you set yourself. Two kinds of prize: this month's item lights up a segment (weekly tasks), and catalog items (stamps, seals and full months add up). Only 6 spots on the street; items swap in and out, nothing piles up. Tear off any task you don't want, no stamps lost.",
          lang)
    }

    /// 页眉小字「本周还剩 N 天 · 周一换新一批」（N = `daysLeftThisWeek`）。
    static func headerSubtitle(now: Date = StreetClock.now(), lang: String = AppLanguage.current) -> String {
        let n = daysLeftThisWeek(now: now)
        return L("本周还剩 \(n) 天 · 周一换新一批", "\(n) days left this week · new batch Monday", lang)
    }

    // MARK: - 整块板

    /// 09 屏整块板，按屏上的顺序：今日 · 记今天的小票 → 今日 · 收摊 → 本月 · 守住本月电力（有电力才有）
    /// → 本周的题（「七天都收摊」→ 轮换题 → AI 题）。
    static func posters(context: ModelContext) -> [BulletinPoster] {
        posters(context: context, env: .current)
    }

    static func posters(context: ModelContext, env: Env) -> [BulletinPoster] {
        let counts = ItemsEngine.counts(context: context)
        var out = [todayLogPoster(context: context, env: env), todayClosePoster(context: context, env: env)]
        if let power = powerPoster(context: context, env: env) { out.append(power) }
        for row in tasks(context: context, env: env) {
            out.append(poster(for: row, counts: counts, context: context, env: env))
        }
        return out
    }

    // MARK: - 现算的三张

    static func todayLogPoster(context: ModelContext, env: Env) -> BulletinPoster {
        let t = template(Key.todayLog)!
        let cal = StreetClock.calendar
        let start = cal.startOfDay(for: env.now)
        let end = cal.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
        let count = receipts(in: start..<end, context: context).count
        let stamps = todayStampCount(dayKey: StreetClock.dayKey(env.now), context: context)
        let done = count >= t.goal
        let reward: (String, String) = done
            ? ("+\(stamps) 章 · 已盖", "+\(ItemsEngine.plural(stamps, "stamp")) · done")
            : ("每张 +1 章", "+1 stamp each")
        return BulletinPoster(id: t.key, taskID: nil, templateKey: t.key, scope: t.scope, isAI: false, isDone: done,
                              progress: count, goal: t.goal, fraction: done ? 1 : 0,
                              titleZh: t.titleZh, titleEn: t.titleEn,
                              detailZh: "\(count) 张 · \(t.detailZh)", detailEn: "\(count) so far · \(t.detailEn)",
                              rewardZh: reward.0, rewardEn: reward.1, prizeZh: "", prizeEn: "")
    }

    static func todayClosePoster(context: ModelContext, env: Env) -> BulletinPoster {
        let t = template(Key.todayClose)!
        let key = StreetClock.dayKey(env.now)
        let closed = ((try? context.fetchCount(FetchDescriptor<DayClose>(predicate: #Predicate { $0.dayKey == key }))) ?? 0) > 0
        // 「+1 封 · 已盖」是补的（词典只有章的「+# 章 · 已盖」）。
        return BulletinPoster(id: t.key, taskID: nil, templateKey: t.key, scope: t.scope, isAI: false, isDone: closed,
                              progress: closed ? 1 : 0, goal: t.goal, fraction: nil,
                              titleZh: t.titleZh, titleEn: t.titleEn, detailZh: t.detailZh, detailEn: t.detailEn,
                              rewardZh: closed ? "+1 封 · 已盖" : "+1 封", rewardEn: closed ? "+1 seal · done" : "+1 seal",
                              prizeZh: "到 24:00", prizeEn: "until 24:00")
    }

    /// 本期有电力计划才有。「剩 £318」= 计划额 − 本期电力口径的花销（店里的小票、计划那个币种、去掉固定账单打的
    /// `source == "bill"`，退款抵回 —— 与 E2 `PowerEngine` 同一个口径，这里自己算，不调它）；结算日 = 本期最后一天；
    /// 进度条 = 本期过了几天（第 24 天 / 30 天 = 0.8，稿图 `pct: 80`）。
    static func powerPoster(context: ModelContext, env: Env) -> BulletinPoster? {
        let t = template(Key.holdPower)!
        let period = currentPeriod(env: env)
        let key = period.key
        let plans = (try? context.fetch(FetchDescriptor<PowerPlan>(predicate: #Predicate { $0.periodKey == key }))) ?? []
        guard let plan = plans.filter({ $0.removedAt == nil }).max(by: { $0.setAt < $1.setAt }) else { return nil }
        let cur = plan.currencyCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let lo = period.start, hi = period.end
        let rows = (try? context.fetch(FetchDescriptor<Transaction>(predicate: #Predicate { $0.date >= lo && $0.date < hi }))) ?? []
        let spentRows = rows.filter {
            $0.countsTowardSpending && $0.source != ReceiptSource.bill
                && $0.currencyCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() == cur
        }
        let spent = MoneyRounding.displaySum(spentRows.map(\.amount), times: 1, to: cur)
        let left = plan.amount - spent
        let cal = StreetClock.calendar
        let lastDay = cal.date(byAdding: .day, value: -1, to: period.end) ?? period.end
        let md = monthDot(lastDay)
        let total = max(1, cal.dateComponents([.day], from: period.start, to: period.end).day ?? 1)
        let index = (cal.dateComponents([.day], from: period.start, to: cal.startOfDay(for: env.now)).day ?? 0) + 1
        let fraction = min(1, max(0, Double(index) / Double(total)))
        let over = left < 0
        let money = wholeMoney(abs(left), cur)
        return BulletinPoster(id: t.key, taskID: nil, templateKey: t.key, scope: t.scope, isAI: false, isDone: false,
                              progress: 0, goal: t.goal, fraction: fraction,
                              titleZh: t.titleZh, titleEn: t.titleEn,
                              detailZh: over ? "多出 \(money) · \(md) 结算 · \(t.detailZh)"
                                             : "剩 \(money) · \(md) 结算 · \(t.detailZh)",
                              detailEn: over ? "\(money) over · settles \(md) · \(t.detailEn)"
                                             : "\(money) left · settles \(md) · \(t.detailEn)",
                              rewardZh: "奖：月结单盖「守」章", rewardEn: "Prize: HELD seal",
                              prizeZh: "只在月结单上", prizeEn: "on the statement")
    }

    // MARK: - 入表的题

    static func poster(for row: BulletinTask, counts: ItemsEngine.Counts, context: ModelContext, env: Env) -> BulletinPoster {
        let p = row.progress, g = max(row.goal, 0)
        let fraction: Double? = g > 0 ? min(1, max(0, Double(p) / Double(g))) : nil
        let detailZh = row.detailZh.isEmpty ? "\(p) / \(g)" : "\(p) / \(g) · \(row.detailZh)"
        let detailEn = row.detailEn.isEmpty ? "\(p) / \(g)" : "\(p) / \(g) · \(row.detailEn)"
        var reward = ("", ""), prize = ("", "")
        let isAI = row.isAI || row.templateKey == BulletinTask.aiTemplateKey
        switch row.templateKey {
        case Key.closeAllWeek:
            let monthKey = sundayMonthKey(weekKey: row.weekKey) ?? ItemsEngine.monthKey(env.now)
            let item = row.rewardItemID.flatMap { ItemsEngine.item(id: $0) }
                ?? ItemsEngine.seasonalItem(month: ItemsEngine.month(ofKey: monthKey) ?? 1)
            let state = ItemsEngine.states(context: context)[item.id]
            let lit = state?.monthKey == monthKey ? min(max(state?.litSegments ?? 0, 0), ItemsEngine.segmentsPerItem) : 0
            let m = item.seasonalMonth ?? (ItemsEngine.month(ofKey: monthKey) ?? 1)
            if row.isDone {
                reward = ("\(item.nameZh)亮了第 \(lit) 段", "\(item.nameEn): part \(lit) lit")
            } else if lit < ItemsEngine.segmentsPerItem {
                reward = ("奖：\(item.nameZh)亮第 \(lit + 1) 段", "Prize: \(inlineName(item)), part \(lit + 1)")
            } else {
                // 补：这个月那件已经亮满（或去年就有了）。
                reward = ("奖：\(item.nameZh)已经亮满", "Prize: \(inlineName(item)), fully lit")
            }
            prize = ("\(ItemsEngine.monthZh(m)) · \(lit) / 4", "\(ItemsEngine.monthEn(m)) · \(lit) / 4")
        case Key.noteReceipts, Key.logDays:
            reward = ("每张 +1 章", "+1 stamp each")
            if let next = ItemsEngine.nextMilestone(kind: .stamps, counts: counts),
               let threshold = next.item.milestone?.threshold {
                prize = ("\(ItemsEngine.grouped(threshold)) 章 → \(next.item.nameZh)",
                         "\(ItemsEngine.grouped(threshold)) stamps → \(next.item.nameEn)")
            }
        case Key.placeless, BulletinTask.aiTemplateKey:
            // 稿图写「+3 章」，但补店名本身不盖章（E1 只给写一句盖章）——数据不说谎，奖励句改成事实（总控 2026-11-09）。「还差 N 章」那句是真的，留着。
            reward = ("写清楚了 · 不扣不加", "Books clear · nothing added or taken")
            if let next = ItemsEngine.nextMilestone(kind: .stamps, counts: counts) {
                prize = ("还差 \(ItemsEngine.grouped(next.remaining)) 章", "\(ItemsEngine.plural(next.remaining, "stamp")) to go")
            }
        default:
            break
        }
        return BulletinPoster(id: row.id.uuidString, taskID: row.id, templateKey: row.templateKey, scope: .week,
                              isAI: isAI, isDone: row.isDone, progress: p, goal: g, fraction: fraction,
                              titleZh: row.titleZh, titleEn: row.titleEn, detailZh: detailZh, detailEn: detailEn,
                              rewardZh: reward.0, rewardEn: reward.1, prizeZh: prize.0, prizeEn: prize.1)
    }

    // MARK: - 小工具

    /// 英文句中的物件名：首字母小写（「Prize: lights, part 3」），A-board 这种保留。
    static func inlineName(_ item: StreetItem) -> String {
        let name = item.nameEn
        guard let first = name.first, name.count > 1 else { return name }
        let second = name[name.index(after: name.startIndex)]
        if second == "-" || second.isUppercase { return name }
        return first.lowercased() + name.dropFirst()
    }

    /// 某一天（`Award.dayKey`）的章：stamp + noteStamp、未撤销。
    static func todayStampCount(dayKey: String, context: ModelContext) -> Int {
        let stamp = AwardKind.stamp.rawValue, note = AwardKind.noteStamp.rawValue
        let descriptor = FetchDescriptor<Award>(predicate: #Predicate {
            $0.dayKey == dayKey && ($0.kind == stamp || $0.kind == note) && $0.revokedAt == nil
        })
        return (try? context.fetchCount(descriptor)) ?? 0
    }

    /// 现在这一期（结账日来自 env）：`[start, end)` 与键（自然月 "2026-11"，其余期首 "2026-11-20"，与契约 §5.1 同口径）。
    static func currentPeriod(env: Env) -> (start: Date, end: Date, key: String) {
        let cal = StreetClock.calendar
        let day = StreetSettings.validBillingDays.contains(env.billingDay) ? env.billingDay : MonthPeriod.natural
        let r = day == MonthPeriod.natural
            ? MonthPeriod.naturalRange(of: env.now, calendar: cal)
            : MonthPeriod.range(of: env.now, calendar: cal, startDay: day)
        let c = cal.dateComponents([.year, .month, .day], from: r.start)
        let key = day == MonthPeriod.natural
            ? String(format: "%04d-%02d", c.year ?? 0, c.month ?? 0)
            : String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
        return (r.start, r.end, key)
    }

    /// 「11.30」。
    static func monthDot(_ d: Date) -> String {
        let c = StreetClock.calendar.dateComponents([.month, .day], from: d)
        return "\(c.month ?? 0).\(c.day ?? 0)"
    }

    /// 整数金额「£318」（契约 §6：电力用整数）：`STMoney.whole`，不跟设备地区（FX-F · SD1）。
    static func wholeMoney(_ value: Double, _ code: String) -> String {
        STMoney.whole(value, code)
    }
}
