//
//  KeeperConversationCopy.swift
//  finance · v7 AI 接口批 · 会话编排自己的几句话（单元 F5；契约 §2.16 的落点表、§2.12 状态表最后一列）
//
//  两个以上单元要用的固定字在 `KeeperChatCopy`（总控）/ `AssistantConsentCopy`（F1）；这里只放会话编排自己说的那几句。
//  英文用直引号（`ST.straightQuotes`）；掌柜的话过 `KeeperWords` 的禁词表（这几句里没有禁词）。
//

import Foundation

enum KeeperConversationCopy {

    /// 契约 §2.16：转发服务回「今天的次数用完了」（`quotaExceeded`）。不给「再试一次」那颗钮（试了也一样）。
    /// 英文照新稿 `i18n-en-7.js` 原字（第三轮 S5 收尾，总控 11-12：again 是给模型答句用的禁词，固定文案不过那张表）。
    static func quotaUsedUp(_ lang: String) -> String {
        L("今天掌柜联网的次数用完了，明天再来；手记照常。",
          "Today's online uses are spent. Try again tomorrow; manual logging works as usual.", lang)
    }

    // MARK: - 第三轮 RS2：订阅那三档（RULINGS F9-50 / 51 / 53；中文是用户定的原字，与新稿 UI-SPEC §3.19「联不上网的几句」逐字一致）。
    //  都不给「再试一次」，也不给「让掌柜联网」。英文照新稿 `i18n-en-7.js`（稿图 137）；第 4 台设备那句第三轮 S5 收尾也跟了英文稿原字
    //  （"Try again tomorrow"：again 是给模型答句用的禁词，固定文案不过那张表 —— 总控 11-12 订正）。

    /// 转发服务的错 → 订阅那三档里的一句；不是这三档 = nil（`landOffline` 照原来的路落）。
    /// `done`：这一轮已经办成的卡的标题。不空 ⇒ 先说办成了什么（RULINGS F9-69，与「今天用完了」那一种同一个开头，`doneThen`）。
    static func subscriptionLine(for error: AssistantTransportError, done: [String] = [], _ lang: String) -> String? {
        switch error {
        case .subscriptionRejected:
            return done.isEmpty ? subscriptionRejected(lang) : doneThen(done, .subscriptionRejected, lang)
        case .subscriptionDeviceLimit(let limit):
            return done.isEmpty ? deviceLimitReached(limit, lang) : doneThen(done, .deviceLimit(limit), lang)
        case .subscriptionPeriodQuotaExceeded(let resetsAt):
            return done.isEmpty ? periodUsedUp(resetsAt: resetsAt, lang) : doneThen(done, .periodUsedUp(resetsAt: resetsAt), lang)
        default:
            return nil
        }
    }

    /// F9-50：服务器说订阅没通过验证（凭据没过 / 苹果说到期 / 已撤销 / 沙盒被拒），本机刷新之后仍认为订着。四种情况同一句，测试版不另说。
    static func subscriptionRejected(_ lang: String) -> String {
        L("订阅没通过验证，这一句没发出去。", "The subscription couldn't be verified, so this wasn't sent.", lang)
    }

    /// 回包没给台数时按几台说（F9-51 的原字「3 台」；与转发服务 `SUBSCRIPTION_MAX_DEVICES` 的默认值同数）。
    static let defaultDeviceLimit = 3

    /// F9-51 / 52：同一笔订阅今天已经在 N 台设备上用过（服务器按一天算）。N 取回包的 `limit`，没给就用 3。
    static func deviceLimitReached(_ limit: Int?, _ lang: String) -> String {
        let n = limit ?? defaultDeviceLimit
        return L("这个订阅今天已经在 \(n) 台设备上用过了，明天再来。",
                 "This subscription has already been used on \(n) \(n == 1 ? "device" : "devices") today. Try again tomorrow.", lang)
    }

    /// F9-53：这一期（跟续费日走）的额度用完了。`resetsAt` = 下一次续费日，按 `STDates.monthDay` 印（「12 月 1 日」/「1 Dec」）；
    /// 没有下一次续费日（回包没带 `resets_at`）⇒ 只说前半句（英文只留前一句）。
    static func periodUsedUp(resetsAt: Date?, _ lang: String) -> String {
        guard let resetsAt else {
            return L("这个月联网的次数用完了。", "This month's online uses are spent.", lang)
        }
        let day = STDates.monthDay(resetsAt, lang: lang)
        return L("这个月联网的次数用完了，\(day)恢复。", "This month's online uses are spent. They reset on \(day).", lang)
    }

    // MARK: - 第四轮 W7 · 审查清单 B8：重试也没用的几种（各一句照实的话，⛔ 不给「再试一次」，也不给「让掌柜联网」）
    //  稿图 173（UI-SPEC §3.23，设计 11-13 补稿）写了四句、说「以开发那边的原句为准」：对得上错误种类的三句照设计的字
    //  （没配服务地址 / 设备验证没过 / 等到明天的「忙」），设计没覆盖的（当天就能再来的「忙」、这一轮先有卡办成的那几种）是 W7 写的；
    //  设计的第三句「刚才没连上，10:24 之后再试。」（握手失败后的冷却期）W7b 接上了：传输现在把冷却期报成单独一档 `handshakeCooldown(until:)`。
    //  第五轮 R5B（稿图 186 · UI-SPEC §3.24）：设计看过 W7 写的那几句之后改了 —— 当天就能再来的「忙」换成「联网的掌柜这会儿满了，HH:MM 之后再来；手记照常。」
    //  （「掌柜联网」→「联网的掌柜」同另外几句一个叫法；「用不了」→「满了」，「用不了」留给「这台设备用不了」那一句；「以后」→「之后」同「10:24 之后再试」），
    //  先办成了一张卡的那几种照这个字接后半句；「「X」已经办好了；」英文一律 is already done（原来写 is done）。那一句排在办成的卡后面（会话编排 `landOffline`）。
    //  ⚠️ 设计没写到、W7 / W7b 照同一口气写的那几句（设备用不了 / 刚才没连上 先办成一张卡的那两种后半句等）仍要给用户过目。
    //  英文照旧用直引号（设计稿是弯撇号）；"Try again after …" 与上面的 "Try again tomorrow" 同一种写法（again 是给模型答句用的禁词，固定文案不过那张表）。

    /// 服务器说要等的秒数不超过这么多：照旧「现在连不上」+「再试一次」（转发服务的限流最长 60 秒，relay/PROTOCOL.md §5；
    /// 上游忙 / 限流、超时的 `Retry-After` 是 1–30 秒）；超过的才换成「几点之后再来」（全服务当天的预算、当天的新登记名额用完，
    /// 等到 UTC 零点）。
    static let retryChipMaxWait: TimeInterval = 60

    /// 转发服务的错 → 重试也没用的那几种里的一句；不是这几种 = nil（`landOffline` 照原来的路落）。
    /// `done`：这一轮已经办成的卡的标题，不空 ⇒ 先说办成了什么（同 R1-12 / F9-69 的 `doneThen`）。`now`：算「几点之后再来」用。
    static func noRetryLine(for error: AssistantTransportError, done: [String] = [], now: Date, _ lang: String) -> String? {
        switch error {
        case .notConfigured:
            // 地址是打包时写进去的：这一版里哪一句都发不出去，所以这一轮不会先有卡办成 —— 只有这一句。
            return notSetUp(lang)
        case .unauthorized:
            return done.isEmpty ? deviceCheckFailed(lang) : doneThen(done, .deviceCheck, lang)
        case .handshakeCooldown(let until):
            // 第四轮 W7b：握手刚失败过、冷却期还没过（`RelayAuthenticator`，5 分钟）。到点之后这一句不自己变，再说一句就照常发。
            return done.isEmpty ? cooldown(until: until, now: now, lang) : doneThen(done, .cooldown(until: until, now: now), lang)
        case .busy(let retryAfter?) where TimeInterval(retryAfter) > retryChipMaxWait:
            let at = now.addingTimeInterval(TimeInterval(retryAfter))
            // 到点那一刻已经是明天（全服务当天的预算 / 新登记名额用完，等到 UTC 零点）⇒ 设计的「今天满了，明天再来」；当天就能再来的说几点。
            if StreetClock.startOfDay(at) > StreetClock.startOfDay(now) {
                return done.isEmpty ? fullForToday(lang) : doneThen(done, .fullForToday, lang)
            }
            return done.isEmpty ? comeBackLater(at: at, now: now, lang) : doneThen(done, .comeBackLater(at: at, now: now), lang)
        default:
            return nil
        }
    }

    /// 没配服务地址（`notConfigured`：这一版打包时 `STRelayBaseURL` 是空的 / 不是 https）。字照稿图 173（设计）。
    static func notSetUp(_ lang: String) -> String {
        L("这一版的掌柜还联不了网，这句没发出去。点招牌手记照常。",
          "This version's Keeper can't go online yet, so this wasn't sent. Logging from a sign works as usual.", lang)
    }

    /// 设备验证没过（`unauthorized`：设备不支持、被停用、重握手之后仍被拒）。字照稿图 173「设备不支持，或者被停用了」那一句（设计）。
    /// 握手失败之后的 5 分钟冷却期不再落这一句：传输报 `handshakeCooldown(until:)`，落下面那一句（W7b）。
    static func deviceCheckFailed(_ lang: String) -> String {
        L("这台设备用不了联网的掌柜。手记、搜索、账本照常。",
          "This device can't use the online Keeper. Logging, search and the ledger work as usual.", lang)
    }

    /// 握手失败之后的冷却期（`handshakeCooldown(until:)`）：字照稿图 173 第 3 句（设计）。`until` = 冷却到点的时刻，印「HH:MM」
    /// （App 算日子的那个时区；到点已是明天就加「明天」，同 `clockTime`）。
    static func cooldown(until: Date, now: Date, _ lang: String) -> String {
        let when = clockTime(until, now: now, lang)
        return L("刚才没连上，\(when) 之后再试。", "Couldn't connect just now. Try again after \(when).", lang)
    }

    /// 要等到明天的「忙」（全服务当天的预算 / 当天的新登记名额用完）。字照稿图 173（设计）。
    static func fullForToday(_ lang: String) -> String {
        L("今天联网的掌柜满了，明天再来；手记照常。",
          "The online Keeper is full for today. Come back tomorrow; manual logging works as usual.", lang)
    }

    /// 要等很久、但当天就能再来的「忙」（`busy(retryAfter:)` 超过 `retryChipMaxWait`，到点还在今天）：说几点之后再来
    /// （`STDates.hm`，App 算日子的那个时区）。字照稿图 186（设计 11-15 改的；W7 原来写的是「掌柜联网这会儿用不了，10:41 以后再来；手记照常。」），
    /// 英文照 `i18n-en-9.js`。
    static func comeBackLater(at: Date, now: Date, _ lang: String) -> String {
        let when = clockTime(at, now: now, lang)
        return L("联网的掌柜这会儿满了，\(when) 之后再来；手记照常。",
                 "The online Keeper is full right now. Come back after \(when); manual logging works as usual.", lang)
    }

    /// 「10:41」/「明天 00:41」（英文「00:41 tomorrow」）。
    static func clockTime(_ at: Date, now: Date, _ lang: String) -> String {
        let hm = STDates.hm(at)
        guard StreetClock.startOfDay(at) > StreetClock.startOfDay(now) else { return hm }
        return L("明天 \(hm)", "\(hm) tomorrow", lang)
    }

    // MARK: - 第四轮 W7b · 稿图 169 / 170：停下之后那一句（点了掌柜条上的停 / 一句话一分钟还没办完）
    //  字照设计（UI-SPEC §3.23）：「停了，这句没办。」「这句一分钟还没办完，我先停了。」「「X」已经办好了；后面的停了。」
    //  「后面的停了。上面这张草稿还在，要记就按「付款」。」；英文照 §3.23 末尾那一行（弯引号换成直引号）。
    //  设计没写的组合（一分钟到点时已经办成了一件 / 已经摆着卡；摆着的是钱庄的草稿「记上」或确认小票「好」）照这几句拼，W7b 写的，⚠️ 要给用户过目。

    /// 停下来的原因。
    enum StopCause: Equatable {
        /// 点了掌柜条上的停（`KeeperConversation.stopCurrentTurn`）。
        case tapped
        /// 一句话的总时限到了（`KeeperTurnGuard.deadline`，60 秒）。
        case deadline
    }

    /// 停的时候还摆着、没按的卡。
    enum PendingCard: Equatable {
        /// 草稿卡；`logs` = 大钮是「记上」（钱庄那几种、别人付的 AA），不是「付款」；`count` = 几张（一句话两笔时两张都还摆着）。
        case draft(logs: Bool, count: Int = 1)
        /// 确认小票（大钮「好」）。
        case confirm(count: Int = 1)
        /// 草稿卡、确认小票混着，或者草稿卡有的「付款」有的「记上」。
        case mixed(count: Int)
    }

    /// 停下之后那一句。`done` = 这一轮已经办成的卡的标题（不空 ⇒ 先说办成了什么，同 F9-69 的写法）；`pending` = 还摆着的那张；
    /// `shown` = 这一轮已经摆出了查到的卡（答案卡、某一天…）：没有办成的、也没有摆着的卡时说「后面的停了」，不说「这句没办」。
    static func stopped(_ cause: StopCause, done: [String] = [], pending: PendingCard? = nil, shown: Bool = false,
                        _ lang: String) -> String {
        let zh = lang.hasPrefix("zh")
        let list = done.joined(separator: zh ? "、" : "; ")
        let head: String
        switch (cause, done.isEmpty, pending == nil && !shown) {
        case (.tapped, true, true):
            head = L("停了，这句没办。", "Stopped. This one wasn't done.", lang)
        case (.deadline, true, true):
            head = L("这句一分钟还没办完，我先停了。", "This one wasn't done after a minute, so I stopped.", lang)
        case (.tapped, true, false):
            head = L("后面的停了。", "The rest was stopped.", lang)
        case (.deadline, true, false):
            head = L("后面的一分钟还没办完，我先停了。", "The rest wasn't done after a minute, so I stopped.", lang)
        case (.tapped, false, _):
            head = L("「\(list)」已经办好了；后面的停了。", "\"\(list)\" is already done; the rest was stopped.", lang)
        case (.deadline, false, _):
            head = L("「\(list)」已经办好了；后面的一分钟还没办完，我先停了。",
                     "\"\(list)\" is already done; the rest wasn't done after a minute, so I stopped.", lang)
        }
        switch pending {
        case nil:
            return head
        case .draft(let logs, 1)?:
            return head + (logs ? L("上面这张草稿还在，要记就按「记上」。", " The draft above is still here; tap Log to save it.", lang)
                                : L("上面这张草稿还在，要记就按「付款」。", " The draft above is still here; tap Pay to log it.", lang))
        case .draft(let logs, let n)?:
            // 一句话两笔、两张都还摆着（W7 之后那一件）：说「这两张」，各按各的。
            let zhN = n == 2 ? "两" : " \(n) ", enN = n == 2 ? "two" : "\(n)"
            return head + (logs ? L("上面这\(zhN)张草稿还在，要记就各按各的「记上」。", " The \(enN) drafts above are still here; tap Log on each one to save it.", lang)
                                : L("上面这\(zhN)张草稿还在，要记就各按各的「付款」。", " The \(enN) drafts above are still here; tap Pay on each one to log it.", lang))
        case .confirm(1)?:
            return head + L("上面这张确认小票还在，要办就按「好」。", " The confirm slip above is still here; tap OK to do it.", lang)
        case .confirm(let n)?:
            let zhN = n == 2 ? "两" : " \(n) ", enN = n == 2 ? "two" : "\(n)"
            return head + L("上面这\(zhN)张确认小票还在，要办就各按各的「好」。", " The \(enN) confirm slips above are still here; tap OK on each one to do it.", lang)
        case .mixed?:
            return head + L("上面这几张卡还在，照样能按。", " The cards above are still here and still work.", lang)
        }
    }

    /// 掌柜引擎的确认小票按了「好」、写成之后，这一轮掌柜说的那一句（契约 §2.12 状态表最后一列「登记时给的那句」）。
    static func proposalDone(_ kind: KeeperProposal.Kind, _ lang: String) -> String {
        switch kind {
        case .undo:
            return L("撤回去了。", "Undone.", lang)
        case .closeDay:
            return L("收好了，日结单打出来了。", "Closed up; the day slip is printed.", lang)
        case .delete:
            return L("删好了，回执里能撤销。", "Deleted. You can undo it in History.", lang)
        default:
            return L("改好了，回执里能撤销。", "Done. You can undo it in History.", lang)
        }
    }

    /// 「打开刚才那笔」要摆的那张小票不在了。
    static func receiptGone(_ lang: String) -> String {
        L("那张小票找不到了。", "That receipt isn't there any more.", lang)
    }

    // MARK: - FX-A

    /// 联网同意在这一句办到一半时撤回了（R1-1 / R3-01）：照实说停下了、没再往外发；这一轮还有摆着的卡就补一句「照样能按」
    /// （卡上的钮写库不需要联网）。不给「再试一次」。
    static func withdrawn(hasPendingCard: Bool, _ lang: String) -> String {
        withdrawn(pendingCards: hasPendingCard ? 1 : 0, lang)
    }
    /// 同上，照还摆着的卡的张数说（W18 跟进：一步几张卡一起摆出来之后，英文两张以上用复数；中文不分）。
    static func withdrawn(pendingCards: Int, _ lang: String) -> String {
        let base = L("联网关掉了，这一句停在这儿，没有再往外发。", "Online access is off, so I stopped here and sent nothing more.", lang)
        guard pendingCards > 0 else { return base }
        return base + stillWorks(pendingCards, lang)
    }

    /// 「摆出来的卡照样能按。」英文照张数（W18 跟进：一张原句不动，两张以上 "The cards above still work."）。
    static func stillWorks(_ cards: Int, _ lang: String) -> String {
        L("摆出来的卡照样能按。", cards > 1 ? " The cards above still work." : " The card above still works.", lang)
    }

    /// 订阅在这一句办到一半时没了（到期 / 退款 / 过了宽限期；第三轮 S1，RULINGS F8-36）：同上面那句的落点，只是照实说停的是订阅
    ///（字从 F8-36 的纸条「订阅 … 到期了 · 掌柜联网停了」与上面那句拼的）。不给「再试一次」。
    static func lapsed(hasPendingCard: Bool, _ lang: String) -> String {
        lapsed(pendingCards: hasPendingCard ? 1 : 0, lang)
    }
    /// 同上，照还摆着的卡的张数说（W18 跟进，同 `withdrawn(pendingCards:)`）。
    static func lapsed(pendingCards: Int, _ lang: String) -> String {
        let base = L("订阅停了，掌柜联网也停了；这一句停在这儿，没有再往外发。",
                     "The subscription has stopped, so the Keeper is offline; I stopped here and sent nothing more.", lang)
        guard pendingCards > 0 else { return base }
        return base + stillWorks(pendingCards, lang)
    }

    /// 这一轮已经有卡办成了、之后才出事（R1-12）：先照实说办成了什么，再说哪一步没接上。`done` = 办成的那几张卡的标题。
    /// 英文开头 "… is already done; "（第五轮 R5B：照 UI-SPEC §3.24 与 §8 词表末行「一律写 is already done」，原来是 "is done"；
    /// 同叫停那几句 `stopped(_:done:)`）。
    static func doneThen(_ done: [String], _ failure: DoneThenFailure, _ lang: String) -> String {
        let list = done.joined(separator: lang.hasPrefix("zh") ? "、" : "; ")
        let head = L("「\(list)」已经办好了；", "\"\(list)\" is already done; ", lang)
        switch failure {
        case .offline:
            return head + L("之后没连上，这句剩下的我答不了。", "then the connection dropped, so I can't finish the rest.", lang)
        case .paperJam:
            return head + L("之后出票口卡纸了，剩下的没答完。", "then the printer jammed, so the rest is unanswered.", lang)
        case .quota:
            // 英文和上面那句用同一套词（uses / spent、manual logging，第三轮 S5 收尾）。
            return head + L("今天掌柜联网的次数用完了，剩下的明天再来；手记照常。",
                            "today's online uses are spent, so the rest waits until tomorrow; manual logging works as usual.", lang)
        // 第三轮 RS2 · RULINGS F9-69：订阅那三档也先说办成了什么；不给「再试一次」。后半截：没通过验证 / 第 4 台设备照上面「今天用完了」
        // 那一句的句式推（「剩下的…」，总控推的，待用户过目）；这个月用完了开头后面直接接用户定的原句。
        case .subscriptionRejected:
            return head + L("订阅没通过验证，剩下的没发出去。", "the subscription couldn't be verified, so the rest wasn't sent.", lang)
        case .deviceLimit(let limit):
            let n = limit ?? defaultDeviceLimit
            return head + L("这个订阅今天已经在 \(n) 台设备上用过了，剩下的明天再来。",
                            "this subscription has already been used on \(n) \(n == 1 ? "device" : "devices") today, so the rest waits until tomorrow.", lang)
        case .periodUsedUp(let resetsAt):
            // 中文不写「剩下的 X 月 X 日恢复」（总控复核：读起来像「剩下的」在恢复）。
            guard let resetsAt else { return head + L("这个月联网的次数用完了。", "this month's online uses are spent.", lang) }
            let day = STDates.monthDay(resetsAt, lang: lang)
            return head + L("这个月联网的次数用完了，\(day)恢复。",
                            "this month's online uses are spent, so the rest waits until they reset on \(day).", lang)
        // 第四轮 W7 · B8：设备验证没过 / 要等很久的「忙」（不给「再试一次」）；B7：叫停（给「再试一次」）。
        case .deviceCheck:
            return head + L("这台设备用不了联网的掌柜，剩下的没发出去。",
                            "this device can't use the online Keeper, so the rest wasn't sent.", lang)
        case .fullForToday:
            return head + L("今天联网的掌柜满了，剩下的明天再来；手记照常。",
                            "the online Keeper is full for today, so the rest waits until tomorrow; manual logging works as usual.", lang)
        case .comeBackLater(let at, let now):
            // 第五轮 R5B：照稿图 186 的例句（「…已经办好了；联网的掌柜这会儿满了，剩下的 11:05 之后再来；手记照常。」，英文照 `i18n-en-9.js`）。
            let when = clockTime(at, now: now, lang)
            return head + L("联网的掌柜这会儿满了，剩下的 \(when) 之后再来；手记照常。",
                            "the online Keeper is full right now, so the rest waits until after \(when); manual logging works as usual.", lang)
        case .cooldown(let until, let now):
            let when = clockTime(until, now: now, lang)
            return head + L("之后没连上，剩下的 \(when) 之后再试。", "then it couldn't connect, so the rest waits until after \(when).", lang)
        }
    }

    enum DoneThenFailure {
        case offline, paperJam, quota
        /// 第三轮 RS2（F9-69）：订阅那三档。
        case subscriptionRejected
        case deviceLimit(Int?)
        case periodUsedUp(resetsAt: Date?)
        /// 第四轮 W7 · B8：设备验证没过；要等到明天的「忙」；要等很久、当天能再来的「忙」（几点之后再来；第五轮 R5B 照稿图 186 改的字）。
        case deviceCheck
        case fullForToday
        case comeBackLater(at: Date, now: Date)
        /// 第四轮 W7b：握手失败之后的冷却期（稿图 173 第 3 句的同类）。叫停 / 一分钟到点不走这里（`stopped(_:done:pending:)`）。
        case cooldown(until: Date, now: Date)
    }

    /// 这一轮已经摆出了查到的卡、之后才连不上（FX-F · Q2；没有写入办成时用，有写入办成的用 `doneThen`）。
    /// ⚠️ 不说「上面 / 下面」：话和卡谁在上由聊天视图定（SMOKE2 §6 的 D2，另一路在改那块的次序），说方位迟早会说反。
    static func shownThenOffline(_ lang: String) -> String {
        L("查到的已经摆出来了；之后没连上，剩下的没说完。", "What I found is shown here; then the connection dropped, so I didn't finish.", lang)
    }

    /// 卡被收起来时那一行小字（R1-13）：被新的一张顶替 / 用户说了不记。
    static func retiredReplaced(_ lang: String) -> String {
        L("下面摆了新的一张，这张收起了", "Replaced by the newer card below", lang)
    }

    static func retiredDropped(_ lang: String) -> String {
        L("你说不记了，这张收起了", "You said to drop it, so it's put away", lang)
    }
}
