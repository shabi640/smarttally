//
//  AIRS2SubscriptionLandingTests.swift
//  financeTests · v7 第三轮 · 单元 RS2：订阅那三档的落点（RULINGS F9-50 / 51 / 53；协议 relay/PROTOCOL.md §5 / §8.5 / §9）
//
//  · 回包 → 传输错：订阅没过的四个码 → `subscriptionRejected`；`subscription_device_limit` → `subscriptionDeviceLimit(limit:)`；
//    `subscription_period_quota_exceeded` → `subscriptionPeriodQuotaExceeded(resetsAt:)`；回包里 `limit` / `resets_at` 有 / 没有 / 格式不对。
//  · 会话编排：三句话中英逐字、没有「再试一次」贴纸、不摆卡、不写库、不退回端侧；抽取那一跳与工具循环两条路一样；
//    这一轮已经有卡办成了 ⇒ 先说「「X」已经办好了；」再说那一档（RULINGS F9-69，中英逐字）；
//    刷新之后本机也不订着了 ⇒ 落「订阅停了」那一套（S1 的路），不说「订阅没通过验证」；原有落点一条不变。
//  英文照新稿 `design/v7-street/mockups/i18n-en-7.js`（稿图 137）；第 4 台设备那句第三轮 S5 收尾也跟了英文稿原字 "Try again tomorrow"
//  （again 是给模型答句用的禁词，固定文案不过那张表 —— 总控 11-12 订正）。
//  ⛔ 不连网、不出现任何真凭据：转发客户端走 F2 的 `URLProtocol` 桩 + 假订阅；会话编排用脚本化的假传输（F5 的 `F5World`）。
//
//  跑法：bash scripts/v7/test.sh financeTests/AIRS2SubscriptionLandingTests
//

import Testing
import Foundation
@testable import finance

@Suite(.v7Serial) @MainActor
struct AIRS2SubscriptionLandingTests {

    /// 2026-12-01T12:00:00Z（1,796,126,400 秒）：UTC−11 到 UTC+11 的本地日子都是 12 月 1 日。
    private static let dec1 = Date(timeIntervalSince1970: 1_796_126_400)

    /// 三档各一句。中文是用户定的原字（与新稿 UI-SPEC §3.19 逐字一致）；英文照新稿 `i18n-en-7.js`（稿图 137）——
    /// 第 4 台设备那句第三轮 S5 收尾也跟了原字（原来 "…today; come back tomorrow."）。
    private static let zhCases: [(AssistantTransportError, String)] = [
        (.subscriptionRejected, "订阅没通过验证，这一句没发出去。"),
        (.subscriptionDeviceLimit(limit: 3), "这个订阅今天已经在 3 台设备上用过了，明天再来。"),
        (.subscriptionDeviceLimit(limit: nil), "这个订阅今天已经在 3 台设备上用过了，明天再来。"),
        (.subscriptionPeriodQuotaExceeded(resetsAt: dec1), "这个月联网的次数用完了，12 月 1 日恢复。"),
        (.subscriptionPeriodQuotaExceeded(resetsAt: nil), "这个月联网的次数用完了。"),
    ]
    private static let enCases: [(AssistantTransportError, String)] = [
        (.subscriptionRejected, "The subscription couldn't be verified, so this wasn't sent."),
        (.subscriptionDeviceLimit(limit: 3), "This subscription has already been used on 3 devices today. Try again tomorrow."),
        (.subscriptionDeviceLimit(limit: nil), "This subscription has already been used on 3 devices today. Try again tomorrow."),
        (.subscriptionPeriodQuotaExceeded(resetsAt: dec1), "This month's online uses are spent. They reset on 1 Dec."),
        (.subscriptionPeriodQuotaExceeded(resetsAt: nil), "This month's online uses are spent."),
    ]

    /// 这一轮已经有卡办成了（RULINGS F9-69）：先说办成了什么，开头与「今天用完了」那一种同一个（`doneThen`）。`#` = 办成的那张卡的标题。
    /// 后半截是总控照「今天用完了」的句式推的（待用户过目）；英文是 RS2 写的。
    /// 第五轮 R5B：开头的英文照设计统一成 "… is already done; "（UI-SPEC §3.24、§8 词表末行；原来是 "is done"）。
    private static let zhDoneCases: [(AssistantTransportError, String)] = [
        (.subscriptionRejected, "「#」已经办好了；订阅没通过验证，剩下的没发出去。"),
        (.subscriptionDeviceLimit(limit: 3), "「#」已经办好了；这个订阅今天已经在 3 台设备上用过了，剩下的明天再来。"),
        (.subscriptionDeviceLimit(limit: nil), "「#」已经办好了；这个订阅今天已经在 3 台设备上用过了，剩下的明天再来。"),
        (.subscriptionPeriodQuotaExceeded(resetsAt: dec1), "「#」已经办好了；这个月联网的次数用完了，12 月 1 日恢复。"),
        (.subscriptionPeriodQuotaExceeded(resetsAt: nil), "「#」已经办好了；这个月联网的次数用完了。"),
    ]
    private static let enDoneCases: [(AssistantTransportError, String)] = [
        (.subscriptionRejected, "\"#\" is already done; the subscription couldn't be verified, so the rest wasn't sent."),
        (.subscriptionDeviceLimit(limit: 3), "\"#\" is already done; this subscription has already been used on 3 devices today, so the rest waits until tomorrow."),
        (.subscriptionDeviceLimit(limit: nil), "\"#\" is already done; this subscription has already been used on 3 devices today, so the rest waits until tomorrow."),
        (.subscriptionPeriodQuotaExceeded(resetsAt: dec1), "\"#\" is already done; this month's online uses are spent, so the rest waits until they reset on 1 Dec."),
        (.subscriptionPeriodQuotaExceeded(resetsAt: nil), "\"#\" is already done; this month's online uses are spent."),
    ]

    /// 把模板里的 `#` 换成卡的标题。
    private static func filled(_ template: String, _ title: String) -> String {
        template.replacingOccurrences(of: "#", with: title)
    }

    /// 带工具那条路上一张会办成的草稿卡（同 FX-F / FX-A 的写法）；英文夹具的店名是 Coffee。
    private static func latte(_ lang: String) -> ScriptedAssistantTransport.Step {
        ScriptedAssistantTransport.toolUse([(id: "p1", name: "propose_receipt",
                                             input: ["amount": .number(4.6), "merchant": "Pret", "shop": .string(lang.hasPrefix("zh") ? "咖啡" : "Coffee")])])
    }

    // MARK: - 回包 → 传输错（纯函数）

    @Test func theFourRejectionCodesMapToSubscriptionRejected() {
        for code in ["subscription_invalid", "subscription_expired", "subscription_revoked", "subscription_sandbox_rejected"] {
            let got = RelayWire.error(status: 403, code: code, retryAfter: nil)
            if got != .subscriptionRejected { Issue.record("\(code) → \(got)") }
        }
    }

    @Test func theDeviceLimitCarriesTheCountOnlyWhenItIsUsable() {
        func map(_ limit: Int?) -> AssistantTransportError {
            RelayWire.error(status: 429, code: "subscription_device_limit", retryAfter: 600, limit: limit)
        }
        #expect(map(3) == .subscriptionDeviceLimit(limit: 3))
        #expect(map(5) == .subscriptionDeviceLimit(limit: 5))
        #expect(map(nil) == .subscriptionDeviceLimit(limit: nil))
        for bad in [0, -1, 101, 95_000] where map(bad) != .subscriptionDeviceLimit(limit: nil) {
            Issue.record("limit \(bad) 应当当没给")
        }
    }

    @Test func thePeriodQuotaCarriesResetsAt() {
        func map(_ date: Date?) -> AssistantTransportError {
            RelayWire.error(status: 429, code: "subscription_period_quota_exceeded", retryAfter: 86_400, resetsAt: date)
        }
        #expect(map(Self.dec1) == .subscriptionPeriodQuotaExceeded(resetsAt: Self.dec1))
        #expect(map(nil) == .subscriptionPeriodQuotaExceeded(resetsAt: nil))
    }

    @Test func resetsAtReadsTheRelaysISOStringAndNothingElse() {
        #expect(RelayWire.resetsAt("2026-12-01T12:00:00.000Z") == Self.dec1)          // 转发服务的写法（`toISOString()`）
        #expect(RelayWire.resetsAt("2026-12-01T12:00:00Z") == Self.dec1)              // 不带毫秒也认
        let bad: [AssistantJSON] = ["", "  ", "tomorrow", "2026-12-01", "12/01/2026", .number(1_796_126_400_000), true]
        for value in bad where RelayWire.resetsAt(value) != nil { Issue.record("\(value.rendered()) 应当读不出") }
        #expect(RelayWire.resetsAt(nil) == nil)
    }

    // MARK: - 经真的转发客户端（F2 的桩）

    @Test func aDeviceLimitAtTheHandshakeCarriesTheCountFromTheReply() async {
        let rig = AIF2Rig()
        rig.relay.sessionReplies = [.json(429, ["error": ["code": "subscription_device_limit", "message": "测试", "retry_after": 7200, "limit": 3],
                                                "request_id": "req_test"], headers: ["Retry-After": "7200"])]
        await #expect(throws: AssistantTransportError.subscriptionDeviceLimit(limit: 3)) { try await rig.transport.send(AIF2Rig.extractRequest()) }
        #expect(rig.relay.requests(to: "/v1/session").count == 1, "不重试")
        #expect(rig.relay.requests(to: "/v1/keeper/messages").isEmpty)
        #expect(rig.subscription.rejections == 0, "不刷新本机的订阅快照")
        #expect(rig.attest.generatedKeys == 1, "不换 key")
    }

    @Test func aPeriodQuotaAtTheKeeperEndpointCarriesResetsAtAndIsNotRetried() async {
        let rig = AIF2Rig()
        rig.relay.keeperReplies = [.json(429, ["error": ["code": "subscription_period_quota_exceeded", "message": "测试", "retry_after": 86400,
                                                         "resets_at": "2026-12-01T12:00:00.000Z"], "request_id": "req_test"])]
        await #expect(throws: AssistantTransportError.subscriptionPeriodQuotaExceeded(resetsAt: Self.dec1)) {
            try await rig.transport.send(AIF2Rig.extractRequest())
        }
        #expect(rig.relay.requests(to: "/v1/keeper/messages").count == 1, "不重发")
        #expect(rig.relay.requests(to: "/v1/session").count == 1, "不重握手")
    }

    /// 回包没带 `resets_at`、带的不是能读的日子：都当没有（那句话只说前半句，不编日子）。
    @Test func aPeriodQuotaWithoutAUsableResetsAtHasNoDate() async {
        let variants: [AssistantJSON?] = [nil, "next month", .number(1_796_126_400)]
        for resets in variants {
            let rig = AIF2Rig()
            var error: [String: AssistantJSON] = ["code": "subscription_period_quota_exceeded", "message": "测试"]
            if let resets { error["resets_at"] = resets }
            rig.relay.keeperReplies = [.json(429, ["error": .object(error), "request_id": "req_test"])]
            await #expect(throws: AssistantTransportError.subscriptionPeriodQuotaExceeded(resetsAt: nil)) {
                try await rig.transport.send(AIF2Rig.extractRequest())
            }
        }
    }

    // MARK: - 三句话本身

    @Test func theLinesAreWordForWordInBothLanguages() {
        for (error, want) in Self.zhCases {
            let got = KeeperConversationCopy.subscriptionLine(for: error, "zh-Hans")
            if got != want { Issue.record("zh \(error) → \(got ?? "nil")，应为 \(want)") }
        }
        for (error, want) in Self.enCases {
            let got = KeeperConversationCopy.subscriptionLine(for: error, "en")
            if got != want { Issue.record("en \(error) → \(got ?? "nil")，应为 \(want)") }
        }
        // 有卡办成了（F9-69）：先说办成了什么
        for (error, template) in Self.zhDoneCases {
            let got = KeeperConversationCopy.subscriptionLine(for: error, done: ["拿铁"], "zh-Hans")
            let want = Self.filled(template, "拿铁")
            if got != want { Issue.record("zh 办成之后 \(error) → \(got ?? "nil")，应为 \(want)") }
        }
        for (error, template) in Self.enDoneCases {
            let got = KeeperConversationCopy.subscriptionLine(for: error, done: ["Latte"], "en")
            let want = Self.filled(template, "Latte")
            if got != want { Issue.record("en 办成之后 \(error) → \(got ?? "nil")，应为 \(want)") }
        }
        // 开头就是「今天用完了」那一种的开头（同一个 `doneThen`）：两张卡照样用顿号 / 分号连
        #expect(KeeperConversationCopy.subscriptionLine(for: .subscriptionRejected, done: ["拿铁", "电费"], "zh-Hans")
                == "「拿铁、电费」已经办好了；订阅没通过验证，剩下的没发出去。")
        #expect(KeeperConversationCopy.doneThen(["拿铁"], .quota, "zh-Hans") == "「拿铁」已经办好了；今天掌柜联网的次数用完了，剩下的明天再来；手记照常。")
        // 台数照回包：给几台说几台；英文一台用单数
        #expect(KeeperConversationCopy.deviceLimitReached(5, "zh-Hans") == "这个订阅今天已经在 5 台设备上用过了，明天再来。")
        #expect(KeeperConversationCopy.deviceLimitReached(1, "en") == "This subscription has already been used on 1 device today. Try again tomorrow.")
        #expect(KeeperConversationCopy.doneThen(["Latte"], .deviceLimit(1), "en")
                == "\"Latte\" is already done; this subscription has already been used on 1 device today, so the rest waits until tomorrow.")
        // 别的错不归这三句
        let others: [AssistantTransportError] = [.offline, .busy(retryAfter: 3), .quotaExceeded(retryAfter: nil), .unauthorized, .consentWithdrawn,
                                                 .notConfigured, .malformed, .contextTooLarge, .server(status: 502), .cancelled]
        for other in others where KeeperConversationCopy.subscriptionLine(for: other, "zh-Hans") != nil {
            Issue.record("\(other) 不该落订阅那三句")
        }
    }

    @Test func theLinesHaveNoForbiddenWordsNoRetryWordingAndStraightQuotes() {
        for lang in ["zh-Hans", "en"] {
            for (error, _) in Self.zhCases {
                for done in [[], ["Pret £4.60"]] {
                    guard let line = KeeperConversationCopy.subscriptionLine(for: error, done: done, lang) else {
                        Issue.record("\(lang) \(error) 没有句子")
                        continue
                    }
                    // 新稿英文 "Try again tomorrow" = 明天再来（固定文案，不是「再试一次」那颗钮；again 是给模型答句用的禁词、固定文案不过那张表 ——
                    // 第三轮 S5 收尾照总控 11-12 订正）：查禁词和「再试一次」之前先把这半句拿掉。
                    let checked = line.replacingOccurrences(of: "Try again tomorrow", with: "")
                    if KeeperWords.containsForbidden(checked) { Issue.record("带了禁词：\(lang) \(line)") }
                    if line != ST.straightQuotes(line) { Issue.record("不是直引号：\(lang) \(line)") }
                    if checked.contains(AssistantConsentCopy.retry(lang)) { Issue.record("句子里带了「再试一次」：\(lang) \(line)") }
                    if line.contains(AssistantConsentCopy.turnOn(lang)) { Issue.record("句子里带了「让掌柜联网」：\(lang) \(line)") }
                }
            }
        }
    }

    // MARK: - 会话编排：落点

    /// 抽取那一跳（`ClaudeKeeperModel`）连不上时带回来的错。
    @Test func theExtractHopLandsEachLineWithoutRetry() async throws {
        for (error, want) in Self.zhCases {
            let w = try F5World(consent: .granted, steps: [.fail(error)])
            w.conversation.entitledReader = { true }
            let before = w.digest
            let turn = await w.say("星巴克 32")
            if turn.say?.text != want { Issue.record("抽取那一跳 \(error) → \(turn.say?.text ?? "nil")") }
            if turn.hasRetry { Issue.record("\(error)：不该有「再试一次」") }
            if !turn.blocks.isEmpty { Issue.record("\(error)：不该摆东西 \(turn.blockNames)") }
            if !w.device.calls.isEmpty { Issue.record("\(error)：不该退回端侧") }
            if w.transport.requests.count != 1 { Issue.record("\(error)：只该发一次，实际 \(w.transport.requests.count)") }
            if w.digest != before { Issue.record("\(error)：库变了") }
        }
    }

    /// 带工具的那条路（`AssistantToolLoop` 的 `.offline(error)`），中英两种语言。
    @Test func theToolLoopLandsEachLineWithoutRetryInBothLanguages() async throws {
        let runs: [(String, [(AssistantTransportError, String)], String)] = [
            ("zh-Hans", Self.zhCases, "帮我看看最近钱都花哪了"),
            ("en", Self.enCases, "where did my money go lately"),
        ]
        for (lang, cases, said) in runs {
            for (error, want) in cases {
                let w = try F5World(lang: lang, consent: .granted, steps: [.fail(error)], cloud: F5SpyModel(route: .outOfScope))
                w.conversation.entitledReader = { true }
                let before = w.digest
                let turn = await w.say(said)
                if turn.say?.text != want { Issue.record("工具循环 \(lang) \(error) → \(turn.say?.text ?? "nil")") }
                if turn.hasRetry { Issue.record("\(lang) \(error)：不该有「再试一次」") }
                if !turn.blocks.isEmpty { Issue.record("\(lang) \(error)：不该摆东西 \(turn.blockNames)") }
                if w.transport.requests.count != 1 { Issue.record("\(lang) \(error)：只该发一次，实际 \(w.transport.requests.count)") }
                if w.digest != before { Issue.record("\(lang) \(error)：库变了") }
            }
        }
    }

    /// 一句话里先办成了一件事（草稿卡按了「好」），工具循环下一发才撞上这三档（RULINGS F9-69）：先说办成了什么，再说那一档；
    /// 中英两种语言逐字，不给「再试一次」。
    @Test func aDoneCardThenTheseThreeSaysWhatIsDoneFirst() async throws {
        // 说的话用 FX-F 里已知会升级到工具那条路的两句；那张草稿卡是脚本里的模型摆的。
        let runs: [(String, [(AssistantTransportError, String)], String)] = [
            ("zh-Hans", Self.zhDoneCases, "帮我看看最近钱都花哪了"),
            ("en", Self.enDoneCases, "where did my money go lately"),
        ]
        for (lang, cases, said) in runs {
            for (error, template) in cases {
                let w = try F5World(lang: lang, consent: .granted, steps: [Self.latte(lang), .fail(error)], cloud: F5SpyModel(route: .outOfScope))
                w.conversation.entitledReader = { true }
                let turn = await w.submitOnly(said)
                let card = try #require(turn.draftCard)
                w.actions.approve(card.previewID)
                await w.settle()
                #expect(card.state == .applied)
                let title = try #require(card.outcome?.title)
                let want = Self.filled(template, title)
                // R5B 跟进（RULINGS H2「第五轮新稿实现时总控定的三处」①）：那一句排在卡后面（`KeeperChatBlock.line`），卡上面没有话。
                if turn.lineTexts != [want] { Issue.record("办成之后 \(lang) \(error) → 卡后面 \(turn.lineTexts)，应为 \(want)") }
                if let above = turn.say?.text { Issue.record("办成之后 \(lang) \(error)：那一句不该印在卡的上面：\(above)") }
                if turn.hasRetry { Issue.record("办成之后 \(lang) \(error)：不该有「再试一次」") }
                if w.transport.requests.count != 2 { Issue.record("办成之后 \(lang) \(error)：应发两次，实际 \(w.transport.requests.count)") }
            }
        }
    }

    /// 服务器说订阅不行、本机刷新之后也不订着了：转发客户端报 `consentWithdrawn`（`AIRS1RelaySubscriptionTests` 钉着），
    /// 会话编排落「订阅停了」那一句（S1 的路），⛔ 不说「订阅没通过验证」、不给「再试一次」。
    /// 「刷新之后不订了」用「请求一发出去订阅这一半就变成 false」来演。
    @Test func aRejectionThatEndsTheSubscriptionLocallyFollowsTheLapsedPath() async throws {
        let w = try F5World(consent: .granted, steps: [.fail(.consentWithdrawn)])
        let transport = w.transport
        w.conversation.entitledReader = { transport.requests.isEmpty }
        let turn = await w.say("星巴克 32")
        #expect(turn.say?.text == KeeperConversationCopy.lapsed(hasPendingCard: false, "zh-Hans"))
        #expect(turn.say?.text != KeeperConversationCopy.subscriptionRejected("zh-Hans"))
        #expect(turn.hasRetry == false)
        #expect(w.transport.requests.count == 1)
    }

    /// 原有落点一条不变：每天那一道照旧「今天掌柜联网的次数用完了…」（不给「再试一次」）；查不到订阅状态（`busy`）/ 连不上
    /// 照旧「现在连不上…」+「再试一次」。
    /// ⚠️ 第四轮 W7（审查清单 B8）改了一行：设备验证没过（`unauthorized`）原来也落「现在连不上…」+「再试一次」，现在换成专门一句、
    /// 不给「再试一次」（设备不支持 / 被停用 / 握手失败后 5 分钟冷却期内，重试都一样；`KeeperConversationCopy.deviceCheckFailed`）。
    @Test func theExistingLandingsAreUnchanged() async throws {
        #expect(KeeperConversationCopy.quotaUsedUp("zh-Hans") == "今天掌柜联网的次数用完了，明天再来；手记照常。")
        #expect(AssistantConsentCopy.offline("zh-Hans") == "现在连不上，这句我答不了。点招牌手记、搜索、账本都照常。")
        let cases: [(AssistantTransportError, String, Bool)] = [
            (.quotaExceeded(retryAfter: 3600), KeeperConversationCopy.quotaUsedUp("zh-Hans"), false),
            (.busy(retryAfter: 30), AssistantConsentCopy.offline("zh-Hans"), true),
            (.offline, AssistantConsentCopy.offline("zh-Hans"), true),
            (.unauthorized, KeeperConversationCopy.deviceCheckFailed("zh-Hans"), false),
        ]
        for (error, want, retry) in cases {
            let w = try F5World(consent: .granted, steps: [.fail(error)])
            w.conversation.entitledReader = { true }
            let turn = await w.say("星巴克 32")
            if turn.say?.text != want { Issue.record("\(error) → \(turn.say?.text ?? "nil")") }
            if turn.hasRetry != retry { Issue.record("\(error)：「再试一次」应为 \(retry)") }
        }
        // 两个码照旧落在原来的档上（订阅当日限量到顶 = 每天那一道；向苹果查不到 = 忙）
        #expect(RelayWire.error(status: 429, code: "subscription_quota_exceeded", retryAfter: 60) == .quotaExceeded(retryAfter: 60))
        #expect(RelayWire.error(status: 503, code: "subscription_check_unavailable", retryAfter: 30) == .busy(retryAfter: 30))
    }
}
