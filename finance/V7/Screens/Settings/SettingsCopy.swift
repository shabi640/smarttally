//
//  SettingsCopy.swift
//  finance · v7 屏幕组 U7（设置）
//
//  16 / 16b 账本设置每一行的小字、右边的值（全部从 `SettingsFacts` 现拼，⛔ 不写死稿图上的数）。
//  中文照 screens.html `settingsPage`（16 / 16b），英文照 i18n-en-1.js 270–312 行与 i18n-en-3.js 346–368 行的同句；
//  稿里没有的变体（没设电力、没有固定账单、结账日是月底……）是 U7 补的，写法跟同一节的语气（U7-NOTES ②）。
//  纯函数：单测（SettingsScreensTests）直接喂 facts 比字。
//

import Foundation

// MARK: - 事实（从引擎读出来的原始数，名字已按语言取好）

/// 16 / 16b 要用的全部事实。`SettingsFacts.collect` 从库里读；单测直接构造。
struct SettingsFacts: Equatable {
    /// 一家定了额度的店（名字已按语言取好）。
    struct Limit: Equatable {
        var shopID: UUID
        var name: String
        var amount: Double
        var currency: String
    }

    /// 一条固定账单（支出档；固定进账不在这里）。
    struct Bill: Equatable {
        var name: String
        var amount: Double
        var currency: String
        /// 每月几号（31 = 月底）
        var day: Int
        var askFirst: Bool
        var isActive: Bool
    }

    // 营业
    var itemSlots: Int = StreetSlot.allCases.count
    var itemsHave: Int = 0
    var itemsTotal: Int = 0
    // 电力和额度
    var powerAmount: Double?
    var powerCurrency: String = "GBP"
    var limits: [Limit] = []
    var openShopCount: Int = 0
    var bills: [Bill] = []
    // 账本
    var billingDay: Int = 1
    /// 固定进账（工资）的日号；没有 = nil
    var payday: Int?
    var defaultShopCount: Int = 0
    var ownShopCount: Int = 0
    var homeCurrency: String = "GBP"
    /// 主币种以外、有店里小票的币种（`StreetEngine.currencies` 去掉主币种）
    var otherStreets: [String] = []
    /// 工资模板的日号与「先问我」
    var salaryDay: Int?
    var salaryAskFirst: Bool = false
    var vault: Double = 0
    var iouCount: Int = 0
    /// 举例用的那条规则（规则页排第一的那条：默认店的街序、掌柜学的在前、用过次数多的在前）
    var exampleRule: (merchant: String, shop: String)?
    var rulesLearned: Int = 0
    var rulesMine: Int = 0
    var historyCount: Int = 0
    var version: String = "1.0"
    var build: String = "1"

    static func == (a: SettingsFacts, b: SettingsFacts) -> Bool {
        a.itemSlots == b.itemSlots && a.itemsHave == b.itemsHave && a.itemsTotal == b.itemsTotal
            && a.powerAmount == b.powerAmount && a.powerCurrency == b.powerCurrency && a.limits == b.limits
            && a.openShopCount == b.openShopCount && a.bills == b.bills && a.billingDay == b.billingDay
            && a.payday == b.payday && a.defaultShopCount == b.defaultShopCount && a.ownShopCount == b.ownShopCount
            && a.homeCurrency == b.homeCurrency && a.otherStreets == b.otherStreets && a.salaryDay == b.salaryDay
            && a.salaryAskFirst == b.salaryAskFirst && a.vault == b.vault && a.iouCount == b.iouCount
            && a.exampleRule?.merchant == b.exampleRule?.merchant && a.exampleRule?.shop == b.exampleRule?.shop
            && a.rulesLearned == b.rulesLearned && a.rulesMine == b.rulesMine && a.historyCount == b.historyCount
            && a.version == b.version && a.build == b.build
    }
}

// MARK: - 拼好的一页字

/// 16 / 16b 每一行显示的字。
struct SettingsSummary: Equatable {
    var itemsSmall = ""
    var powerSmall = "", powerValue = ""
    var limitsSmall = "", limitsValue = ""
    /// 「按店定额度」点进去：定了额度的第一家店（没有 = 进店的管理）
    var limitTargetShopID: UUID?
    var billsSmall = "", billsValue = ""
    var periodSmall = "", periodValue = ""
    var shopsLabel = "", shopsValue = ""
    var currencyLabel = "", currencySmall = "", currencyValue = ""
    var bankSmall = "", bankValue = ""
    var rulesSmall = "", rulesValue = ""
    var historyValue = ""
    var guideValue = ""
    var widgetsValue = ""
    var shortcutsValue = ""
    var aboutSmall = "", aboutValue = ""

    static func make(_ f: SettingsFacts, lang: String) -> SettingsSummary {
        var s = SettingsSummary()
        s.itemsSmall = SettingsCopy.itemsSmall(slots: f.itemSlots, have: f.itemsHave, total: f.itemsTotal, lang: lang)
        s.powerSmall = SettingsCopy.powerSmall(amount: f.powerAmount, currency: f.powerCurrency, lang: lang)
        s.powerValue = SettingsCopy.powerValue(amount: f.powerAmount, currency: f.powerCurrency, lang: lang)
        s.limitsSmall = SettingsCopy.limitsSmall(f.limits, openShops: f.openShopCount, lang: lang)
        s.limitsValue = "\(f.limits.count) / \(f.openShopCount)"
        s.limitTargetShopID = f.limits.first?.shopID
        s.billsSmall = SettingsCopy.billsSmall(f.bills, home: f.homeCurrency, lang: lang)
        s.billsValue = SettingsCopy.count(f.bills.filter(\.isActive).count, lang: lang)
        s.periodSmall = SettingsCopy.periodSmall(billingDay: f.billingDay, payday: f.payday, lang: lang)
        s.periodValue = SettingsCopy.dayValue(f.billingDay, lang: lang)
        s.shopsLabel = SettingsCopy.shopsLabel(defaults: f.defaultShopCount, own: f.ownShopCount, lang: lang)
        s.shopsValue = SettingsCopy.shopsValue(f.defaultShopCount + f.ownShopCount, lang: lang)
        s.currencyLabel = SettingsCopy.currencyLabel(f.homeCurrency, lang: lang)
        s.currencySmall = SettingsCopy.currencySmall(others: f.otherStreets, lang: lang)
        s.currencyValue = f.homeCurrency
        s.bankSmall = SettingsCopy.bankSmall(salaryDay: f.salaryDay, salaryAskFirst: f.salaryAskFirst, vault: f.vault,
                                             currency: f.homeCurrency, iouCount: f.iouCount, lang: lang)
        s.bankValue = L("\(BankCounter.allCases.count) 个柜台", SettingsCopy.plural(BankCounter.allCases.count, "counter"), lang)
        s.rulesSmall = SettingsCopy.rulesSmall(example: f.exampleRule, learned: f.rulesLearned, mine: f.rulesMine, lang: lang)
        s.rulesValue = SettingsCopy.count(f.rulesLearned + f.rulesMine, lang: lang)
        s.historyValue = SettingsCopy.count(f.historyCount, lang: lang)
        s.guideValue = L("\(OnboardingStep.allCases.count) 步", SettingsCopy.plural(OnboardingStep.allCases.count, "step"), lang)
        s.widgetsValue = L("\(SettingsCopy.widgetKinds) 种", SettingsCopy.plural(SettingsCopy.widgetKinds, "kind"), lang)
        // 英文只印数（稿图词典 `scv::# 种` → `#`：「2 kinds」会把标题挤成两行、整行高出一半）；上一行「主屏小组件」照旧是 6 kinds
        s.shortcutsValue = L("\(ShortcutsGuideCopy.kindCount) 种", "\(ShortcutsGuideCopy.kindCount)", lang)
        s.aboutSmall = SettingsCopy.aboutSmall(version: f.version, build: f.build, lang: lang)
        s.aboutValue = f.version
        return s
    }
}

// MARK: - 文案

enum SettingsCopy {

    /// 主屏小组件的种数：今天 · 记一笔 · 街 · 钱庄 · 本月已花 · 锁屏（UI-SPEC §3.17 a6a78010 加了「本月已花」；16b 稿图那行小字没跟着改，
    /// 这里按真有的种数写 —— 总控 2026-11-09）。
    static let widgetKinds = 6
    /// 回执页只给看最近 20 条（UI-SPEC 52 屏、`HistoryEngine.visible(limit:)` 的默认值）。
    static let historyVisibleLimit = 20

    static func zh(_ lang: String) -> Bool { lang.hasPrefix("zh") }

    /// 英文序数（1st 2nd 3rd … 31st；词典 `O()`）。
    static func ordinal(_ n: Int) -> String { PeriodEngine.ordinal(n) }

    /// 英文复数（1 step / 4 steps；词典 `P()`）。
    static func plural(_ n: Int, _ word: String) -> String { "\(n) \(word)\(n == 1 ? "" : "s")" }

    /// 「23 条」/ "23"（词典 `"# 条": "#"`）。
    static func count(_ n: Int, lang: String) -> String { L("\(n) 条", "\(n)", lang) }

    // MARK: 营业

    /// 「6 个位置 · 有了 11 / 32 · 换着挂」
    static func itemsSmall(slots: Int, have: Int, total: Int, lang: String) -> String {
        L("\(slots) 个位置 · 有了 \(have) / \(total) · 换着挂", "\(slots) spots · own \(have) / \(total) · swap any time", lang)
    }

    // MARK: 电力和额度

    /// 「£1,200 · 不含房租和订阅 · 不设就只看花了多少」；没设 → 「没设 · …」
    static func powerSmall(amount: Double?, currency: String, lang: String) -> String {
        let head = amount.map { U7Money.whole($0, currency) } ?? L("没设", "Not set", lang)
        return L("\(head) · 不含房租和订阅 · 不设就只看花了多少", "\(head) · excludes rent and subs · unset = just watch", lang)
    }

    static func powerValue(amount: Double?, currency: String, lang: String) -> String {
        amount.map { U7Money.whole($0, currency) } ?? L("没设", "Off", lang)
    }

    /// 「2 家定了 · 咖啡 £120 · 买买 £150 · 其他没定，一样记」（最多列三家，多的写「…」；全定了就不说「其他」）
    static func limitsSmall(_ limits: [SettingsFacts.Limit], openShops: Int, lang: String) -> String {
        guard !limits.isEmpty else {
            return L("还没定 · 进店页就能定，不定一样记", "None set · set one on a shop page; logged the same either way", lang)
        }
        var parts = limits.prefix(3).map { "\($0.name) \(U7Money.whole($0.amount, $0.currency))" }
        if limits.count > 3 { parts.append("…") }
        let list = parts.joined(separator: " · ")
        let rest = limits.count < openShops
        let zhText = "\(limits.count) 家定了 · \(list)" + (rest ? " · 其他没定，一样记" : "")
        let enText = "\(limits.count) set · \(list)" + (rest ? " · others unset, logged the same" : "")
        return L(zh: zhText, en: enText, lang)
    }

    /// 「房租 1,200 · 6 号 / Netflix 15.99 · 6 号 / 电费 62 · 24 号 先问我 / Spotify 停了」（最多列四条）
    static func billsSmall(_ bills: [SettingsFacts.Bill], home: String, lang: String) -> String {
        guard !bills.isEmpty else {
            return L("还没有 · 房租、订阅这类每月固定的放这儿", "None yet · rent, subscriptions and other monthly costs go here", lang)
        }
        var parts = bills.prefix(4).map { b -> String in
            guard b.isActive else { return L("\(b.name) 停了", "\(b.name) paused", lang) }
            let money = U7Money.plain(b.amount, b.currency, home: home)
            let day = dayPhrase(b.day, lang: lang)
            let ask = b.askFirst ? L(" 先问我", " ask me", lang) : ""
            return "\(b.name) \(money) · \(day)\(ask)"
        }
        if bills.count > 4 { parts.append("…") }
        return parts.joined(separator: " / ")
    }

    /// 账单 / 结账日的「6 号」/ "6th"；31 =「月底」/ "month end"。
    static func dayPhrase(_ day: Int, lang: String) -> String {
        if day >= StreetSettings.monthEndBillingDay { return L("月底", "month end", lang) }
        return L("\(day) 号", ordinal(day), lang)
    }

    // MARK: 账本

    /// 结账日那一行右边：「1 号」/ "1st"；31 →「月底」/ "Month end"。
    static func dayValue(_ day: Int, lang: String) -> String {
        if day >= StreetSettings.monthEndBillingDay { return L("月底", "Month end", lang) }
        return L("\(day) 号", ordinal(day), lang)
    }

    /// 「现在 1 号 · 自然月 · 发薪日 20 号的人改成 20 号，电力也从那天算」
    static func periodSmall(billingDay day: Int, payday: Int?, lang: String) -> String {
        if day == MonthPeriod.natural {
            if let p = payday, p != MonthPeriod.natural {
                if p >= StreetSettings.monthEndBillingDay {
                    return L("现在 1 号 · 自然月 · 月底发薪的人改成月底，电力也从那天算",
                             "Now the 1st · calendar month · paid at month end? Switch to month end and power restarts that day", lang)
                }
                return L("现在 1 号 · 自然月 · 发薪日 \(p) 号的人改成 \(p) 号，电力也从那天算",
                         "Now the 1st · calendar month · paid on the \(ordinal(p))? Switch to the \(ordinal(p)) and power restarts that day", lang)
            }
            return L("现在 1 号 · 自然月 · 改成发薪日，电力也从那天算",
                     "Now the 1st · calendar month · switch to payday and power restarts that day", lang)
        }
        if day >= StreetSettings.monthEndBillingDay {
            return L("现在月底 · 每月最后一天起 · 电力从那天重新满", "Now month end · from the last day · power refills that day", lang)
        }
        if day == payday {
            return L("现在 \(day) 号 · 发薪日 · 电力从那天重新满", "Now the \(ordinal(day)) · payday · power refills that day", lang)
        }
        return L("现在 \(day) 号 · 电力从那天重新满", "Now the \(ordinal(day)) · power refills that day", lang)
    }

    /// 「店 · 9 家 + 1 家自己开的」/ "Shops · 9 + 1 of your own"
    static func shopsLabel(defaults: Int, own: Int, lang: String) -> String {
        own > 0 ? L("店 · \(defaults) 家 + \(own) 家自己开的", "Shops · \(defaults) + \(own) of your own", lang)
                : L("店 · \(defaults) 家", "Shops · \(defaults)", lang)
    }

    static func shopsValue(_ n: Int, lang: String) -> String { L("\(n) 家", plural(n, "shop"), lang) }

    /// 「主币种 · 英镑街」/ "Main currency · £ street"
    static func currencyLabel(_ code: String, lang: String) -> String {
        L("主币种 · \(CurrencyCatalog.streetZh(code))", "Main currency · \(CurrencyCatalog.symbolStreetEn(code))", lang)
    }

    /// 「别的币种各自一条街，永远不相加 · 日元街 1 条」/ "… · 1 yen street"
    static func currencySmall(others: [String], lang: String) -> String {
        let head = L("别的币种各自一条街，永远不相加", "Each currency is its own street, never summed", lang)
        guard !others.isEmpty else { return head }
        if others.count == 1 {
            let o = others[0]
            return head + L(" · \(CurrencyCatalog.streetZh(o)) 1 条", " · 1 \(CurrencyCatalog.shortNameEn(o)) street", lang)
        }
        let zhNames = others.map(CurrencyCatalog.streetZh).joined(separator: "、")
        let enNames = others.map(CurrencyCatalog.shortNameEn).joined(separator: ", ")
        return head + L(zh: " · \(zhNames) \(others.count) 条", en: " · \(others.count) streets: \(enNames)", lang)
    }

    /// 「工资 20 号自动进 · 金库 £2,150 · 5 张欠条；都不算花掉、不进电力」
    static func bankSmall(salaryDay: Int?, salaryAskFirst: Bool, vault: Double, currency: String,
                          iouCount: Int, lang: String) -> String {
        var zhParts: [String] = [], enParts: [String] = []
        if let d = salaryDay {
            let zhDay = d >= StreetSettings.monthEndBillingDay ? "月底" : "\(d) 号"
            let enDay = d >= StreetSettings.monthEndBillingDay ? "at month end" : "on the \(ordinal(d))"
            zhParts.append(salaryAskFirst ? "工资 \(zhDay) 先问我" : "工资 \(zhDay)自动进")
            enParts.append(salaryAskFirst ? "Salary \(enDay) · ask me" : "Salary in \(enDay)")
        }
        let money = U7Money.whole(vault, currency)
        zhParts.append("金库 \(money)")
        enParts.append(enParts.isEmpty ? "Vault \(money)" : "vault \(money)")
        zhParts.append(iouCount > 0 ? "\(iouCount) 张欠条" : "没有欠条")
        enParts.append(iouCount > 0 ? plural(iouCount, "IOU") : "no IOUs")
        return L(zh: zhParts.joined(separator: " · ") + "；都不算花掉、不进电力",
                 en: enParts.joined(separator: " · ") + "; none count as spending or power", lang)
    }

    /// 「星巴克 → 咖啡铺这类 · 掌柜学的 17 条 · 你定的 6 条」/ "e.g. Starbucks → Coffee · 17 learned · 6 set by you"
    static func rulesSmall(example: (merchant: String, shop: String)?, learned: Int, mine: Int, lang: String) -> String {
        guard learned + mine > 0 else {
            return L("还没有 · 记几笔掌柜就学会", "None yet · the Keeper learns as you log", lang)
        }
        let counts = L("掌柜学的 \(learned) 条 · 你定的 \(mine) 条", "\(learned) learned · \(mine) set by you", lang)
        guard let e = example else { return counts }
        return L(zh: "\(e.merchant) → \(e.shop)这类 · \(counts)", en: "e.g. \(e.merchant) → \(e.shop) · \(counts)", lang)
    }

    /// 「版本 1.0 (7) · 隐私政策 · 条款 · 评分 · 反馈 · 开源许可」
    /// 「掌柜联网」那一行（F1；稿图 16b 没有这一行，照「小票带位置」那种开关行加在「掌柜的规则」上面）。
    static func consentLabel(lang: String) -> String { L("掌柜联网", "Keeper online", lang) }

    // 小字：五种状态各一句（新稿 145），在 `SubscriptionConsentCopy`（第三轮 S4；原来那句「开着：…；关着：掌柜不联网」随之不用了）。

    static func aboutSmall(version: String, build: String, lang: String) -> String {
        L("版本 \(version) (\(build)) · 隐私政策 · 条款 · 评分 · 反馈 · 开源许可",
          "Version \(version) (\(build)) · privacy · terms · rate · feedback · licences", lang)
    }
}

// MARK: - 金额（K2 起转调设计层的 `STMoney`；原来转调 E7 的 `KeeperMoney`，二者逐字相同 —— `STFormatTests` 钉着）

enum U7Money {
    /// 「£1,200」（店面、电力、额度用整数，契约 §6）
    static func whole(_ value: Double, _ code: String) -> String { STMoney.whole(value, code) }

    /// 「£46.20」
    static func exact(_ value: Double, _ code: String) -> String { STMoney.exact(value, code) }

    /// 不带符号的数：整数「1,200」、有零头「15.99」（16 固定账单那一行的写法）；不是主币种的照样带符号，免得混着看。
    static func plain(_ value: Double, _ code: String, home: String) -> String {
        let c = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let isWhole = (value * 100).rounded() == (value.rounded() * 100)
        let body = isWhole ? STMoney.whole(value, c) : STMoney.exact(value, c)
        guard c == home.uppercased() else { return body }
        let symbol = STMoney.symbol(c)
        return body.hasPrefix(symbol) ? String(body.dropFirst(symbol.count)) : body
    }

    /// 只要数字、千分位、不带符号：「1200」→「1,200」（键盘输入框、掌柜那句「这个月电力 1200」不带千分位，另见调用处）。
    /// `STMoney` 没有「Double 取整再分组」这一样（`grouped` 收 Int），照旧用 `KeeperMoney.plain`。
    static func grouped(_ value: Double) -> String { KeeperMoney.plain(value) }
}
