//
//  PaywallCopy.swift
//  finance · v7 第三轮 · 单元 S2a —— 订阅页一族的字（99 / 102 / 111、同意卡那一行价钱、恢复之后那一句）
//
//  版式与字照稿图 383eaeea（screens.html `paywall()`、UI-SPEC §3.19；英文照 i18n-en-7.js，没有的照 i18n-en-6.js）。
//  S4（2026-11-12）：新稿已经按 RULINGS F8-32 把字改成讲「掌柜联网」的，这里一律换成新稿原字；还和新稿不一样的地方
//  标了「⚠️ 不同」并写了缘故（汇总在 docs/v7/ai/S4-NOTES.md 改字表 ①）。
//  价钱一律是快照里 StoreKit 给的写法（`SubscriptionPrice.display`），这里只把它嵌进句子，⛔ 不自己拼符号（F8-33）。
//  2026-11-17（设计 §3.27，R7B）：多一段 `fact`（联网时话和账发给谁、先问、有用量上限，不写数）；111 小票去掉中间一行。
//

import Foundation

enum PaywallCopy {

    // MARK: 顶条

    /// 左上的标（稿图 `guide::订阅`）。
    static func tag(_ lang: String) -> String { L("订阅", "SUBSCRIPTION", lang) }

    /// 99 / 146 顶条。
    static func titleFresh(_ lang: String) -> String { L("让掌柜联网，先用一个月", "Try the Keeper online", lang) }

    /// 111 顶条。
    static func titleReturning(_ lang: String) -> String { L("续上，掌柜接着联网", "Back online", lang) }

    /// 稿图没有这一种（还不知道这个人能不能用首月免费）：不许诺免费，只说这是什么。
    static func titlePlain(_ lang: String) -> String { L("订阅 · 让掌柜联网", "Put the Keeper online", lang) }

    static func restore(_ lang: String) -> String { L("恢复购买", "Restore", lang) }

    // MARK: 价钱黑块

    /// 黑块小标题（英文稿只有 "SMART TALLY MONTHLY"）。
    static func blockKicker(_ lang: String) -> String { L("SMART TALLY 月付 · 掌柜联网", "SMART TALLY MONTHLY", lang) }

    static func tagFree(_ lang: String) -> String { L("首月免费", "First month free", lang) }
    static func tagChargedToday(_ lang: String) -> String { L("今天扣款", "Charged today", lang) }
    static func blockSide(_ lang: String) -> String { L("每月 · 自动续\n随时能取消", "a month · auto-renews\ncancel any time", lang) }
    static func nothingToday(_ lang: String) -> String { L("今天不扣钱", "Nothing to pay today", lang) }
    static func firstCharge(day: String, price: String, _ lang: String) -> String {
        L("\(day) 第一次扣 \(price)", "First charge \(day) · \(price)", lang)
    }
    static func chargedToday(price: String, _ lang: String) -> String { L("今天扣 \(price)", "\(price) today", lang) }
    static func thenMonthly(dayOfMonth: Int, _ lang: String) -> String {
        L("之后每月 \(dayOfMonth) 号", "Then the \(STDates.ordinal(dayOfMonth)), monthly", lang)
    }

    // MARK: 「首月怎么算」/「续上之后」那张小票

    static func howFreshHead(_ lang: String) -> String { L("HOW · 首月怎么算", "HOW THE FREE MONTH WORKS", lang) }
    static func howReturningHead(_ lang: String) -> String { L("HOW · 续上之后", "WHEN YOU COME BACK", lang) }
    static func today(_ md: String, _ lang: String) -> String { L("今天 \(md)", "TODAY \(md)", lang) }
    static func todayShort(_ lang: String) -> String { L("今天", "today", lang) }

    /// 99 小票第一行；设置 › 订阅（103 / 134）小票第一行是同一句（`SubscriptionManageModel` 调这里）。
    static func rowStart(_ lang: String) -> String { L("掌柜开始联网", "Keeper goes online", lang) }
    static func rowStartSub(md: String, weekday: String, _ lang: String) -> String {
        L("\(md) \(weekday) · 首月免费", "\(weekday) \(md) · first month free", lang)
    }
    static func rowRemind(_ lang: String) -> String { L("提醒你一次", "One reminder", lang) }
    static func rowRemindSub(days: Int, _ lang: String) -> String {
        L("还剩 \(days) 天的时候 · 通知 + 街上一张纸条", "\(days) days before · alert + street note", lang)
    }
    static func rowFirstCharge(_ lang: String) -> String { L("第一次扣款", "First charge", lang) }
    static func rowFirstChargeSub(dayOfMonth: Int, _ lang: String) -> String {
        L("之后每月 \(dayOfMonth) 号 · 自动续", "then the \(STDates.ordinal(dayOfMonth)) monthly · auto-renews", lang)
    }
    static func dueToday(_ lang: String) -> String { L("今天要付", "DUE TODAY", lang) }
    /// 英文稿 "Cancel a day ahead: £0" 把币种和写法写死了：那个零换成快照里首月的价钱（StoreKit 的写法，「£0.00」）。中文是原字。
    static func cancelAhead(free: String, _ lang: String) -> String {
        L("最晚提前一天取消，就不扣", "Cancel a day ahead: \(free)", lang)
    }
    static func keepsWorking(_ lang: String) -> String { L("取消了也能联网到当期结束", "Stays online to period end", lang) }

    /// 111 小票第一行。
    static func rowChargeNow(_ lang: String) -> String { L("扣第一笔 · 掌柜马上联网", "First charge · online at once", lang) }
    static func rowChargeNowSub(md: String, weekday: String, _ lang: String) -> String {
        L("\(md) \(weekday) · 首月免费只有一次，用过了", "\(weekday) \(md) · free month already used", lang)
    }
    static func rowThenMonthly(dayOfMonth: Int, _ lang: String) -> String { thenMonthly(dayOfMonth: dayOfMonth, lang) }
    static func rowThenMonthlySub(_ lang: String) -> String {
        L("自动续 · 最晚提前一天取消就不扣", "Auto-renews · cancel a day ahead", lang)
    }

    /// 111 小票那两行（RULINGS F9-57 原来是三行）。第二行写「设置 › 订阅 · 随时」（订阅小票 101 / 123 / 135 上写的是「账本设置 › 订阅 · 随时」）。
    /// 2026-11-17 设计 §3.27（第 7、9 件「为了放得下，订阅页动了这几处」）去掉了中间那一行「记账、收摊、账本 | 照常，不看订阅」
    /// （为订阅页多出来的那一段让地方；底下那段自动续的说明里本来就有这句：「不订也行：记账、收摊、账本照常……」，所以信息没丢）。
    static func returningLines(_ lang: String) -> [(String, String)] {
        [(L("掌柜", "Keeper", lang), L("续上之前不联网", "offline until you resubscribe", lang)),
         (L("取消", "Cancel", lang), L("设置 › 订阅 · 随时", "Settings › Subscription", lang))]
    }

    /// 订阅小票（101 / 123 / 135）取消那一行（「账本设置」= 16 那一页的名字）。
    static func cancelWhere(_ lang: String) -> String { L("账本设置 › 订阅 · 随时", "Settings › Subscription · any time", lang) }

    // MARK: 联网掌柜能办的

    /// 小标题（RULINGS F9-55：说成「更强」而不是「才有」）。
    static func includedKicker(_ lang: String) -> String {
        L("ONLINE · 联网掌柜能办的", "ONLINE · WHAT THE KEEPER CAN DO", lang)
    }

    /// 那排六枚（RULINGS F9-68：用设计新写的这一套，英文照 i18n-en-7）。99 / 102 / 111 / 146 都是这一排。
    static func includedChips(_ lang: String) -> [String] {
        [L("记 AA、借还", "Splits & IOUs", lang),
         L("翻账本答问", "Ledger answers", lang),
         L("月结单、趋势", "Statements, trends", lang),
         L("批量改账", "Bulk edits", lang),
         L("带你去办事", "Guided tasks", lang),
         L("答为什么", "Explains why", lang)]
    }

    /// 小标签那一排下面、自动续那段说明上面的一段（上架审核要的：说清联网时话和账发给谁、先问、有用量上限）。
    /// 字照 UI-SPEC §3.27 第 7、9 件那张两行的表 / screens.html `PW_FACT`；英文照 i18n-en-11.js 末尾七条拼起来。
    /// **不写任何数**（上限是多少不写：设计的理由是上限按花费算、换不成「每天几句」，写个大概的数就是骗人）。
    /// 订阅页（99 / 102 / 111 / 146）和设置 › 订阅（没订过，134）都调这一处，Duo 的订阅页（153 / 164）以后也调。
    /// 加粗三处（按先后）：`掌柜 AI` / `发之前先问你，同意了才发` / `每天、每月有用量上限`。
    /// 2026-11-18 所有者定（总控转述）：同意卡、订阅页、设置小字不点名，说「掌柜 AI」；关于页、帮助照旧点名。
    /// （原来第一处写「Anthropic 的 AI（Claude）」；中文模板里「发给」后面原来有个空格、因为原来是拉丁字母打头，现在去掉了。）
    static func fact(_ lang: String) -> (text: String, bold: [String]) {
        let who = L("掌柜 AI", "Keeper AI", lang)
        let asks = L("发之前先问你，同意了才发", "it asks first and sends only if you agree", lang)
        let limits = L("每天、每月有用量上限", "Daily and monthly usage limits", lang)
        return (L("联网时，你说的话和查到的账会发给\(who)；\(asks)。联网\(limits)，到了会告诉你。",
                  "What you say and what the Keeper looks up go to \(who); \(asks). \(limits) apply; it tells you when you hit one.", lang),
                [who, asks, limits])
    }

    /// 自动续的说明。`price == nil`（没取到）= 不写数。
    static func renewNote(price: String?, _ lang: String) -> String {
        let tail = L("不订也行：记账、收摊、账本照常，掌柜用手机自带的。",
                     "Optional: logging and the ledger work without it; the Keeper stays on-device.", lang)
        if let price {
            return L("订阅会自动续：每月 \(price)，直到你取消。在 iPhone「设置 › Apple 账户 › 订阅」里随时能取消。",
                     "Renews at \(price) a month until you cancel (Settings › Apple Account › Subscriptions). ", lang) + tail
        }
        return L("订阅会自动续，直到你取消。在 iPhone「设置 › Apple 账户 › 订阅」里随时能取消。",
                 "Renews every month until you cancel (Settings › Apple Account › Subscriptions). ", lang) + tail
    }

    /// `renewNote` 里界面上的名字（按先后；窄屏折行时一整块不拆，设计 D/answers.md 2.5）。块要连着句里挨着的收尾标点写：
    /// 中文是「「设置」「Apple 账户」「订阅」」，前后的引号属于第一块和最后一块的头尾（折行件按字符范围认块）。字一个没改。
    static func renewNoteBlocks(_ lang: String) -> [String] {
        lang.hasPrefix("zh") ? ["「设置", "Apple 账户", "订阅」"] : ["Apple Account"]
    }

    static func haveCode(_ lang: String) -> String { L("有优惠码？", "Have a code?", lang) }
    static func terms(_ lang: String) -> String { L("使用条款", "Terms of use", lang) }
    static func privacy(_ lang: String) -> String { L("隐私政策", "Privacy policy", lang) }

    /// 钮那一栏左边那颗（F8-34）：第一次打开（引导走完 / 跳过）写「先不订，进街区」；从掌柜、设置、别的页进来的写「先不订」（146 / 111），
    /// 回来的地方。英文两种都是 "Not now"（i18n-en-7）。
    static func notNow(_ source: PaywallSource, _ lang: String) -> String {
        source == .onboarding ? L("先不订，进街区", "Not now", lang) : L("先不订", "Not now", lang)
    }

    // MARK: 钮和它上面那一行

    static func perMonth(_ price: String, _ lang: String) -> String { L("\(price) / 月", "\(price) / month", lang) }

    /// 「首月免费 · 今天 £0.00 · 12 月 1 日起 £2.99 / 月」；粗的是两个钱数。
    static func captionFresh(today: String, from: String, price: String, _ lang: String) -> (text: String, bold: [String]) {
        let monthly = perMonth(price, lang)
        return (L("首月免费 · 今天 \(today) · \(from)起 \(monthly)", "1st month free · today \(today) · from \(from) \(monthly)", lang),
                [today, monthly])
    }

    /// 「今天扣 £2.99 · 之后每月 3 号 · 随时能取消」。
    static func captionReturning(price: String, dayOfMonth: Int, _ lang: String) -> (text: String, bold: [String]) {
        (L("今天扣 \(price) · 之后每月 \(dayOfMonth) 号 · 随时能取消",
           "Today: \(price) · then the \(STDates.ordinal(dayOfMonth)) monthly · cancel any time", lang), [price])
    }

    /// 稿图没有这一种（不知道首月免不免）：不替苹果说今天扣多少。
    static func captionPlain(price: String, _ lang: String) -> (text: String, bold: [String]) {
        let monthly = perMonth(price, lang)
        return (L("\(monthly) · 今天要付多少，Apple 的确认弹层上写着", "\(monthly) · Apple's sheet shows what's due today", lang), [monthly])
    }

    static func subscribe(price: String?, _ lang: String) -> String {
        guard let price else { return L("开始订阅", "Subscribe", lang) }
        return L("开始订阅 · \(perMonth(price, lang))", "Subscribe · \(perMonth(price, lang))", lang)
    }
    static func resubscribe(price: String, _ lang: String) -> String {
        L("续上 · \(perMonth(price, lang))", "Resubscribe · \(perMonth(price, lang))", lang)
    }
    static func tryAgain(price: String?, _ lang: String) -> String {
        guard let price else { return L("再试一次", "Try again", lang) }
        return L("再试一次 · \(perMonth(price, lang))", "Try again · \(perMonth(price, lang))", lang)
    }
    static func waitingButton(_ lang: String) -> String { L("等批准中", "Waiting for approval", lang) }

    // MARK: 钮上面那张纸条（稿图 §3.19「订阅页上的纸条」）

    /// 小字那一行 + 正文 + 正文里加粗的那一段。
    static func notice(_ notice: PaywallNotice, _ lang: String) -> (small: String, text: String, bold: [String]) {
        switch notice {
        case .failed:
            // 102：纸条上不带 Apple 给的那句原因（新稿 §3.19「订阅页上的纸条」；几种没过的原因同一句）。
            return (L("NOT DONE · 没订成 · 这次没扣钱", "NOT DONE · NOTHING WAS CHARGED", lang),
                    L("掌柜先用手机自带的。想联网，再试一次；不想订，点「先不订」。",
                      "The Keeper stays on-device for now. Try again to go online, or tap Not now.", lang), [])
        case .waiting:
            return (L("WAITING · 等批准 · 还没扣钱", "WAITING · NOT CHARGED YET", lang),
                    L("批了自动订上，不用再点；今天之内没消息就再试一次。",
                      "Once approved you're subscribed, no need to tap again; if nothing by tonight, try again.", lang), [])
        case .offline(let step):
            let small = L("OFFLINE · 连不上 App Store", "OFFLINE · CAN'T REACH THE APP STORE", lang)
            switch step {
            case .catalog:
                return (small, L("连上网就能看到价钱。",
                                 "Reconnect to see the price.", lang), [])
            case .purchase:
                return (small, L("这次没订成，也没扣钱。连上网再试一次。", "Not subscribed and nothing charged. Reconnect and try again.", lang), [])
            case .restore:
                return (small, L("这次没查成。连上网再点「恢复购买」。", "Couldn't check this time. Reconnect and tap Restore again.", lang), [])
            case .redeem:
                return (small, L("兑换的弹层没开成。连上网再试一次。", "Apple's redeem sheet didn't open. Reconnect and try again.", lang), [])
            }
        case .notFound:
            return (L("NOT FOUND · 这个 Apple 账户下没有订阅", "NOT FOUND · NO SUBSCRIPTION ON THIS APPLE ACCOUNT", lang),
                    L("换一个 Apple 账户试试，或者直接订。", "Try another Apple Account, or subscribe here.", lang), [])
        }
    }

    // MARK: 恢复购买找到了

    /// 恢复购买找到了（新稿 §3.19：「订阅恢复了 · 掌柜能联网到 12.01」）。掌柜在条上说这一句；日子给不出就只说前半句。
    static func restored(until end: Date?, lang: String) -> String {
        guard let end else { return L("订阅恢复了。", "Subscription restored.", lang) }
        return L("订阅恢复了 · 掌柜能联网到 \(STDates.md(end))", "Subscription restored · Keeper online until \(STDates.monthDay(end, lang: lang))", lang)
    }

    // MARK: 同意卡上那一行价钱（F8-43）

    /// 同意卡（88）上第三行「联网要订阅 | £2.99 / 月 · 首月免费」：没订阅的人才有；能用首月免费才写「首月免费」；价钱没取到写「—」（不写数）。
    /// 已经订着 = nil（不显示 —— 「订着 · 还没点过同意」的人看到的是不带价钱那一行的卡）。
    static func consentPriceLine(_ snapshot: SubscriptionSnapshot, lang: String) -> (label: String, value: String)? {
        guard !snapshot.cloudEntitled else { return nil }
        let label = L("联网要订阅", "Online needs", lang)
        guard let price = snapshot.price?.display else { return (label, "—") }
        let free = snapshot.introEligible == true && snapshot.intro?.mode == .freeTrial
        return (label, free ? L("\(price) / 月 · 首月免费", "\(price) / month · 1st month free", lang) : perMonth(price, lang))
    }

    // MARK: 53 底下那一行价钱

    /// 53 底下那一行（新稿：「£2.99 每月 · 只管掌柜联网 · 首月免费 · 记账不收钱」）。用不上首月免费的人去掉「首月免费」那一截（新稿没画这一种）。
    /// 已经订着、或价钱没取到 = nil（那一行不画）。
    static func onboardingPriceLine(_ snapshot: SubscriptionSnapshot, lang: String) -> (price: String, text: String)? {
        guard !snapshot.cloudEntitled, let price = snapshot.price?.display else { return nil }
        let free = snapshot.introEligible == true && snapshot.intro?.mode == .freeTrial
        let text = free
            ? L("每月 · 只管掌柜联网 · 首月免费 · 记账不收钱", "a month · Keeper online only · logging is free", lang)
            : L("每月 · 只管掌柜联网 · 记账不收钱", "a month · Keeper online only · logging is free", lang)
        return (price, text)
    }

    // MARK: 小工具

    /// 「周日」/ "Sun"（稿图 99「11.01 周日 · 首月免费」、111「12.03 周四」）。
    static func weekday(_ date: Date, _ lang: String, calendar: Calendar = StreetClock.calendar) -> String {
        let i = max(0, min(6, calendar.component(.weekday, from: date) - 1))
        return lang.hasPrefix("zh") ? ["周日", "周一", "周二", "周三", "周四", "周五", "周六"][i]
                                    : ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"][i]
    }

    /// 小票行右边不带符号的数（「0.00」「2.99」）：位数跟币种，同 App 里别的小票行。
    static func bare(_ price: SubscriptionPrice) -> String {
        STMoney.bare(NSDecimalNumber(decimal: price.amount).doubleValue, price.currencyCode)
    }
}
