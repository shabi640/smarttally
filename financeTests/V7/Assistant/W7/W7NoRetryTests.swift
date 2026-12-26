//
//  W7NoRetryTests.swift
//  financeTests · v7 AI 接口批 · 第四轮 W7：重试也没用的错不给「再试一次」（审查清单 B8）
//
//  没配服务地址（`notConfigured`）、设备验证没过（`unauthorized`：设备不支持 App Attest / 被停用 / 握手失败后的 5 分钟冷却期内，
//  传输报的都是这一档）、要等很久的「忙」（`busy(retryAfter:)` 超过 60 秒：全服务当天预算用完、当天新登记名额用完，都是等到 UTC 零点）。
//  落点：各一句照实的话，⛔ 不给「再试一次」；等得不久的「忙」（转发服务的限流最长 60 秒）照旧「现在连不上」+「再试一次」。
//  字：稿图 173（设计 11-13 补稿）对得上的三句照设计（没配服务地址 / 设备验证没过 / 等到明天的「忙」），当天就能再来的「忙」与先有卡办成的几种是 W7 写的。
//  第五轮 R5B（稿图 186 · UI-SPEC §3.24）：当天就能再来的「忙」换成设计的字「联网的掌柜这会儿满了，HH:MM 之后再来；手记照常。」（英文照 `i18n-en-9.js`）；
//  先有卡办成的那几种英文一律 is already done，那一句排在卡后面（`KeeperChatBlock.line`，不再是 `turn.say`）。这几处的期望跟着改了。
//  夹具：F5 的 `F5World`；⛔ 不连网、不出现任何 key、不跑真模型。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct W7NoRetryTests {

    /// 重试也没用的三档。
    nonisolated static let pointless: [AssistantTransportError] = [.notConfigured, .unauthorized, .busy(retryAfter: 3_600)]

    // MARK: - 改之前会红的：这几档落的是「现在连不上」+「再试一次」

    /// 带工具那条路（`AssistantToolLoop` 回 `.offline(error)`）。
    @Test(arguments: pointless)
    func theToolLoopGivesNoRetryWhenRetryingCannotHelp(_ error: AssistantTransportError) async throws {
        let w = try F5World(consent: .granted, steps: [.fail(error)], cloud: F5SpyModel(route: .outOfScope))
        w.conversation.entitledReader = { true }
        let before = w.digest
        let turn = await w.say("帮我看看这个")
        #expect(turn.hasRetry == false, "\(error)：重试也没用，不该给「再试一次」")
        #expect(turn.say?.text != AssistantConsentCopy.offline("zh-Hans"), "\(error)：不该说「现在连不上」")
        #expect(turn.blocks.isEmpty)
        #expect(w.transport.requests.count == 1)
        #expect(w.digest == before)
    }

    /// 改前：抽取那一跳（`ClaudeKeeperModel.takeFailure()` 交回来的错）。第四轮 W14（RULINGS H4-104）起联网时不再发抽取 ——
    /// 「星巴克 32」第一发就是工具循环（真的 `ClaudeKeeperModel` 一次都没调），落点同上一条。
    @Test(arguments: pointless)
    func aPlainLogSentenceGivesNoRetryWhenRetryingCannotHelp(_ error: AssistantTransportError) async throws {
        let w = try F5World(consent: .granted, steps: [.fail(error)])
        w.conversation.entitledReader = { true }
        let turn = await w.say("星巴克 32")
        #expect(w.transport.requests.map(\.route) == [.tools])
        #expect(turn.hasRetry == false, "\(error)：重试也没用，不该给「再试一次」")
        #expect(turn.say?.text != AssistantConsentCopy.offline("zh-Hans"))
        #expect(turn.blocks.isEmpty)
        #expect(w.device.calls.isEmpty)                                    // ⛔ 不退回端侧
    }

    // MARK: - 不变的：等一会儿就好的照旧「现在连不上」+「再试一次」

    @Test(arguments: [AssistantTransportError.busy(retryAfter: nil), .busy(retryAfter: 1), .busy(retryAfter: 60), .offline,
                      .server(status: 502), .malformed])
    func aShortWaitKeepsTheRetryChip(_ error: AssistantTransportError) async throws {
        let w = try F5World(consent: .granted, steps: [.fail(error)], cloud: F5SpyModel(route: .outOfScope))
        w.conversation.entitledReader = { true }
        let turn = await w.say("帮我看看这个")
        #expect(turn.say?.text == AssistantConsentCopy.offline("zh-Hans"), "\(error)")
        #expect(turn.hasRetry, "\(error)：等一会儿就好，应给「再试一次」")
    }

    // MARK: - 改了之后：每一档落哪一句（逐字，中英；稿图那一刻是 2026-11-24 09:41）

    nonisolated static let zhLines: [(AssistantTransportError, String)] = [
        (.notConfigured, "这一版的掌柜还联不了网，这句没发出去。点招牌手记照常。"),
        (.unauthorized, "这台设备用不了联网的掌柜。手记、搜索、账本照常。"),
        (.busy(retryAfter: 3_600), "联网的掌柜这会儿满了，10:41 之后再来；手记照常。"),          // R5B：照稿图 186 改字
        (.busy(retryAfter: 61), "联网的掌柜这会儿满了，09:42 之后再来；手记照常。"),
        (.busy(retryAfter: 15 * 3_600), "今天联网的掌柜满了，明天再来；手记照常。"),
        // 第四轮 W7b：握手失败之后的冷却期（稿图 173 第 3 句）—— 到点的时刻由传输给（`handshakeCooldown(until:)`）。
        (.handshakeCooldown(until: MockupFixture.date(2026, 11, 24, 9, 46)), "刚才没连上，09:46 之后再试。"),
    ]

    nonisolated static let enLines: [(AssistantTransportError, String)] = [
        (.notConfigured, "This version's Keeper can't go online yet, so this wasn't sent. Logging from a sign works as usual."),
        (.unauthorized, "This device can't use the online Keeper. Logging, search and the ledger work as usual."),
        (.busy(retryAfter: 3_600), "The online Keeper is full right now. Come back after 10:41; manual logging works as usual."),
        (.busy(retryAfter: 15 * 3_600), "The online Keeper is full for today. Come back tomorrow; manual logging works as usual."),
        (.handshakeCooldown(until: MockupFixture.date(2026, 11, 24, 9, 46)), "Couldn't connect just now. Try again after 09:46."),
    ]

    @Test func eachPointlessErrorHasItsOwnLineInBothLanguages() async throws {
        let runs: [(String, [(AssistantTransportError, String)], String)] = [
            ("zh-Hans", Self.zhLines, "帮我看看这个"),
            ("en", Self.enLines, "take a look at this"),
        ]
        for (lang, cases, said) in runs {
            for (error, want) in cases {
                let w = try F5World(lang: lang, consent: .granted, steps: [.fail(error)], cloud: F5SpyModel(route: .outOfScope))
                w.conversation.entitledReader = { true }
                let turn = await w.say(said)
                if turn.say?.text != want { Issue.record("\(lang) \(error) → \(turn.say?.text ?? "nil")，应为 \(want)") }
                if turn.hasRetry { Issue.record("\(lang) \(error)：不该有「再试一次」") }
                if turn.needsCloudBlock != nil { Issue.record("\(lang) \(error)：不该有「让掌柜联网」") }
            }
        }
    }

    /// 这一轮已经有卡办成了、之后才撞上（同 R1-12 / F9-69）：先说办成了什么。没配服务地址那一档到不了这里（哪一发都发不出去）。
    /// R5B（稿图 186 · UI-SPEC §3.24「这一句排在卡后面」）：那一句排在办成的卡后面（`KeeperChatBlock.line`），不再印在卡的上面（`turn.say`）。
    @Test func aDoneCardThenAPointlessErrorSaysWhatIsDoneFirst() async throws {
        let cases: [(AssistantTransportError, (String) -> String)] = [
            (.unauthorized, { "「\($0)」已经办好了；这台设备用不了联网的掌柜，剩下的没发出去。" }),
            (.busy(retryAfter: 3_600), { "「\($0)」已经办好了；联网的掌柜这会儿满了，剩下的 10:41 之后再来；手记照常。" }),
            (.busy(retryAfter: 15 * 3_600), { "「\($0)」已经办好了；今天联网的掌柜满了，剩下的明天再来；手记照常。" }),
            (.handshakeCooldown(until: MockupFixture.date(2026, 11, 24, 9, 46)), { "「\($0)」已经办好了；之后没连上，剩下的 09:46 之后再试。" }),
        ]
        for (error, want) in cases {
            let w = try F5World(consent: .granted, steps: [
                ScriptedAssistantTransport.toolUse([(id: "p1", name: "propose_receipt", input: ["amount": .number(4.6), "merchant": "Pret", "shop": "咖啡"])]),
                .fail(error),
            ], cloud: F5SpyModel(route: .outOfScope))
            w.conversation.entitledReader = { true }
            let turn = await w.submitOnly("早上那杯拿铁 4.6 帮我记上")
            let card = try #require(turn.draftCard)
            w.actions.approve(card.previewID)
            await w.settle()
            let title = try #require(card.outcome?.title)
            if turn.lineTexts != [want(title)] { Issue.record("\(error) → 卡后面 \(turn.lineTexts)，应为 \(want(title))") }
            if let above = turn.say?.text { Issue.record("\(error)：那一句不该印在卡的上面：\(above)") }
            if turn.hasRetry { Issue.record("\(error)：不该有「再试一次」") }
        }
        #expect(KeeperConversationCopy.doneThen(["Latte"], .deviceCheck, "en")
                == "\"Latte\" is already done; this device can't use the online Keeper, so the rest wasn't sent.")
        #expect(KeeperConversationCopy.doneThen(["Latte"], .fullForToday, "en")
                == "\"Latte\" is already done; the online Keeper is full for today, so the rest waits until tomorrow; manual logging works as usual.")
        let now = MockupFixture.now
        #expect(KeeperConversationCopy.doneThen(["Latte"], .comeBackLater(at: now.addingTimeInterval(3_600), now: now), "en")
                == "\"Latte\" is already done; the online Keeper is full right now, so the rest waits until after 10:41; manual logging works as usual.")
    }

    /// 新写的句子（含叫停那几句）：没有禁词（英文 "Try again after" 是固定文案，同 "Try again tomorrow"，先拿掉再查）、直引号、
    /// 句子里不带「再试一次」「让掌柜联网」的字。
    @Test func theNewLinesHaveNoForbiddenWordsAndStraightQuotes() {
        let now = MockupFixture.now
        for lang in ["zh-Hans", "en"] {
            var lines = [KeeperConversationCopy.notSetUp(lang), KeeperConversationCopy.deviceCheckFailed(lang), KeeperConversationCopy.fullForToday(lang),
                         KeeperConversationCopy.comeBackLater(at: now.addingTimeInterval(3_600), now: now, lang),
                         KeeperConversationCopy.comeBackLater(at: now.addingTimeInterval(15 * 3_600), now: now, lang),
                         KeeperConversationCopy.cooldown(until: now.addingTimeInterval(300), now: now, lang)]
            // W7b · 稿图 169 / 170：停下之后那几句（两种原因 × 有没有办成 × 摆着什么卡 × 有没有查到的卡）
            for cause in [KeeperConversationCopy.StopCause.tapped, .deadline] {
                for done in [[], ["Pret £4.60"]] {
                    for pending in [nil, KeeperConversationCopy.PendingCard.draft(logs: false), .draft(logs: true), .confirm(),
                                    .draft(logs: false, count: 2), .draft(logs: true, count: 3), .confirm(count: 2), .mixed(count: 2)] {
                        lines.append(KeeperConversationCopy.stopped(cause, done: done, pending: pending, lang))
                    }
                }
                lines.append(KeeperConversationCopy.stopped(cause, shown: true, lang))
            }
            for failure in [KeeperConversationCopy.DoneThenFailure.deviceCheck, .fullForToday, .comeBackLater(at: now.addingTimeInterval(3_600), now: now),
                            .cooldown(until: now.addingTimeInterval(300), now: now)] {
                lines.append(KeeperConversationCopy.doneThen(["Pret £4.60"], failure, lang))
            }
            for line in lines {
                let checked = line.replacingOccurrences(of: "Try again after", with: "")
                if KeeperWords.containsForbidden(checked) { Issue.record("带了禁词：\(lang) \(line)") }
                if line != ST.straightQuotes(line) { Issue.record("不是直引号：\(lang) \(line)") }
                if checked.contains(AssistantConsentCopy.retry(lang)) { Issue.record("句子里带了「再试一次」：\(lang) \(line)") }
                if line.contains(AssistantConsentCopy.turnOn(lang)) { Issue.record("句子里带了「让掌柜联网」：\(lang) \(line)") }
            }
        }
        // 「几点以后再来」的边：正好 60 秒照旧给「再试一次」（nil = 不归这几句），61 秒起换句子。
        #expect(KeeperConversationCopy.noRetryLine(for: .busy(retryAfter: 60), now: now, "zh-Hans") == nil)
        #expect(KeeperConversationCopy.noRetryLine(for: .busy(retryAfter: nil), now: now, "zh-Hans") == nil)
        #expect(KeeperConversationCopy.noRetryLine(for: .busy(retryAfter: 61), now: now, "zh-Hans") != nil)
        for other: AssistantTransportError in [.offline, .malformed, .server(status: 502), .contextTooLarge, .cancelled, .consentWithdrawn,
                                               .quotaExceeded(retryAfter: 3_600), .subscriptionRejected] {
            if KeeperConversationCopy.noRetryLine(for: other, now: now, "zh-Hans") != nil { Issue.record("\(other) 不该落这几句") }
        }
    }
}
