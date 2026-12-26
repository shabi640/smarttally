//
//  S1SubscriptionRulesTests.swift
//  financeTests · v7 第三轮 · 单元 S1 —— 问订阅的事由规则答（RULINGS F8-44；稿图 112）
//
//  · 认句子：「怎么订阅」「订阅到哪天」「怎么取消订阅」「我有个优惠码」；「把 Netflix 的订阅取消」只在固定账单里有那一条时接。
//  · 不误伤：说订阅铺的（花了多少、额度）、带金额的、别家的订阅、原来就有规则的那些句子，一律不接（逐句回归）。
//  · 答句：八档状态各说什么（数只从快照来，给不出的不印）、去处条去哪。
//  · 两个大脑都答得了：联网的那只不发任何请求，没联网的那只不碰模型。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct S1SubscriptionRulesTests {

    typealias Rules = KeeperSubscriptionRules
    typealias Copy = KeeperSubscriptionCopy

    private let netflix = KeeperSubscriptionAsk.BillRef(id: UUID(), name: "Netflix", amount: 15.99, currency: "GBP", day: 6)
    private var bills: [KeeperSubscriptionAsk.BillRef] {
        [netflix,
         KeeperSubscriptionAsk.BillRef(id: UUID(), name: "房租", amount: 950, currency: "GBP", day: 1),
         KeeperSubscriptionAsk.BillRef(id: UUID(), name: "Smart Tally 月付", amount: 2.99, currency: "GBP", day: 1)]
    }

    // MARK: - 认句子

    @Test func recognisesTheFourQuestions() {
        let table: [(String, KeeperSubscriptionAsk)] = [
            ("订阅到哪天", .status), ("我的订阅到哪天", .status), ("订阅什么时候到期", .status), ("订阅下次什么时候扣", .status),
            ("订阅还有几天", .status), ("我订阅了吗", .status), ("订阅下次扣多少钱", .status), ("Smart Tally 的订阅到哪天", .status),
            ("When does my subscription renew", .status), ("when does my subscription end?", .status), ("am I subscribed", .status),
            ("My subscription", .status),                                     // 90「看」那一排的英文例句（i18n-en-6 `egp::订阅到哪天`；S4 合线时加）
            ("怎么订阅", .howTo), ("在哪订阅", .howTo), ("我要订阅", .howTo), ("我想订阅掌柜联网", .howTo), ("如何订阅", .howTo),
            ("how do I subscribe", .howTo), ("How to subscribe?", .howTo),
            ("怎么取消订阅", .cancel), ("取消订阅", .cancel), ("我要取消订阅", .cancel), ("把订阅取消", .cancel), ("把我的订阅取消", .cancel),
            ("订阅怎么取消", .cancel), ("不想订阅了怎么办", .cancel), ("取消 Smart Tally 的订阅", .cancel),
            ("How do I cancel my subscription", .cancel), ("cancel subscription", .cancel), ("how do i unsubscribe", .cancel),
            ("我有个优惠码", .promoCode), ("有优惠码怎么用", .promoCode), ("I have a promo code", .promoCode), ("where do I enter an offer code", .promoCode),
        ]
        for (text, want) in table {
            let got = Rules.ask(text, bills: bills)
            if got != want { Issue.record("「\(text)」应认成 \(want)，实际 \(String(describing: got))") }
        }
    }

    @Test func otherServicesOnlyWhenTheFixedBillExists() {
        // 稿图 112 第三句：固定账单里有 Netflix ⇒ 带去停那条固定账单。
        #expect(Rules.ask("把 Netflix 的订阅取消", bills: bills) == .otherService(name: "Netflix", bill: netflix))
        #expect(Rules.ask("取消netflix订阅", bills: bills) == .otherService(name: "Netflix", bill: netflix))
        #expect(Rules.ask("cancel my Netflix subscription", bills: bills) == .otherService(name: "Netflix", bill: netflix))
        // 固定账单里没有那一家：不接，照原来的路走（不当成我们自己的订阅）。
        #expect(Rules.ask("把爱奇艺的订阅取消", bills: bills) == nil)
        #expect(Rules.ask("取消 Spotify 订阅", bills: bills) == nil)
        #expect(Rules.ask("cancel my Spotify subscription", bills: bills) == nil)
        #expect(Rules.ask("把 Netflix 的订阅取消", bills: []) == nil)
        // 问别家那一条的日子：不接。
        #expect(Rules.ask("Netflix 订阅到哪天", bills: bills) == nil)
        #expect(Rules.ask("when does my Netflix subscription renew", bills: bills) == nil)
        #expect(Rules.ask("爱奇艺订阅到哪天", bills: bills) == nil)
        #expect(Rules.ask("我要订阅爱奇艺", bills: bills) == nil)
        #expect(Rules.ask("怎么订阅 Spotify", bills: bills) == nil)
        #expect(Rules.ask("cancel my Apple Music subscription", bills: bills) == nil)
        // 我们自己那条月费账单的名字不算「别家」。
        #expect(Rules.ask("把 Smart Tally 月付的订阅取消", bills: bills) == .cancel)
    }

    @Test func doesNotCaptureShopOrLedgerSentences() {
        // 「订阅」是街上的订阅铺：问花销、设额度、记一笔，都不是 App 的订阅。连同原来就有规则的句子逐句回归。
        let untouched = [
            "订阅花了多少", "这个月订阅多少钱", "订阅铺这个月花了多少", "订阅一共多少", "上个月订阅花了多少钱", "订阅铺还剩多少",
            "订阅铺的额度改成 30", "把订阅的额度取消", "取消订阅铺的额度", "订阅店定个额度", "订阅 9.99", "Netflix 订阅 15.99",
            "how much did I spend on subscriptions", "subscriptions this month", "Netflix 15.99",
            "星巴克 32", "这个月咖啡多少", "电力还剩多少", "收摊", "看上个月的月结单", "8 号那天买了什么", "看趋势",
            "阿明还欠我多少", "工资 3200", "这个贴税", "撤销", "续费房租", "退订", "",
        ]
        for text in untouched {
            let got = Rules.ask(text, bills: bills)
            if got != nil { Issue.record("「\(text)」不该被订阅的规则接走，实际 \(String(describing: got))") }
        }
    }

    // MARK: - 答句

    @Test func statusLinePerState() {
        let zh = "zh-Hans"
        func say(_ f: SubscriptionFixture, _ lang: String = "zh-Hans") -> String { Copy.reply(.status, snapshot: f.snapshot, lang: lang).say }
        // 稿图 112 第一句（订阅中）逐字、加粗照稿图（两路逐字相同，S4 合线留的是同一句）。
        #expect(say(.active) == "订阅中，下次 12.01 扣 £2.99；到现在一共付了 £8.97。")
        #expect(Copy.reply(.status, snapshot: SubscriptionFixture.active.snapshot, lang: zh).bold == ["下次 12.01 扣 £2.99"])
        #expect(say(.active, "en") == "Active. Next charge 1 Dec: £2.99; you've paid £8.97 so far.")
        #expect(Copy.reply(.status, snapshot: SubscriptionFixture.active.snapshot, lang: "en").bold == ["Next charge 1 Dec: £2.99"])
        // 别的几档新稿没画：照新稿状态表与到期纸条（110 / 129 / 130）的说法 —— 讲「掌柜联网」到哪天、停了之后用手机自带的（S4 改字表 ②）。
        #expect(say(.trial) == "首月免费中，12.01 第一次扣 £2.99；到现在一共付了 £0.00。")
        #expect(say(.cancelled) == "已经取消了，能联网到 12.01，之后不扣钱。")
        #expect(say(.grace) == "这一期的月费没扣成，还能联网到 12.17；更新一下付款方式就好。")
        #expect(say(.retry) == "月费没扣成，掌柜联网先停了，现在用手机自带的；付款方式更新好、补扣成了，就接着联网。")
        #expect(say(.expired) == "订阅 12.01 到期了，掌柜联网停了，现在用手机自带的；记账、收摊、账本照常。")
        #expect(say(.revoked) == "Apple 把 11.01 那笔月费退回去了，掌柜联网停了，现在用手机自带的；记账、收摊、账本照常。")
        #expect(say(.never) == "订阅只管掌柜联网；不订也行，记账、收摊、账本照常，掌柜用手机自带的。每月 £2.99，首月免费，随时能取消。")
        // 优惠价照下一次真要扣的数说，开头是「优惠中」（设置第一行、黑块的标也是这个词）。
        #expect(say(.promo) == "优惠中，下次 12.01 扣 £1.49；到现在一共付了 £8.97。")
        // 给不出的不印：下次扣多少不知道 ⇒ 只说会自动续。
        var bare = SubscriptionFixture.active.snapshot
        bare.nextCharge?.price = nil
        bare.totalPaid = nil
        #expect(Copy.reply(.status, snapshot: bare, lang: zh).say == "订阅中，会自动续。")
        #expect(say(.grace, "en") == "This month's fee didn't go through; it stays online until 17 Dec. Update your payment method.")
        #expect(say(.expired, "en") == "The subscription ended on 1 Dec, so the Keeper is offline. It's on-device for now; logging and the ledger work as usual.")
        // 11 档 × 两种语言 × 每一问：都有一句，英文里没有弯引号，掌柜的禁词（failed / again / 失败 / 又 / 才 …）一个不沾（含去处条的两行）。
        let asks: [KeeperSubscriptionAsk] = [.status, .howTo, .cancel, .promoCode, .otherService(name: "Netflix", bill: netflix)]
        for fixture in SubscriptionFixture.allCases {
            for lang in [zh, "en"] {
                for ask in asks {
                    let reply = Copy.reply(ask, snapshot: fixture.snapshot, lang: lang)
                    let lines = [reply.say, reply.strip?.title ?? "", reply.strip?.sub ?? ""] + reply.bold
                    #expect(reply.say.isEmpty == false)
                    for line in lines {
                        #expect(line == ST.straightQuotes(line))
                        if KeeperWords.containsForbidden(line) { Issue.record("带了禁词：\(fixture.rawValue) \(lang) \(line)") }
                    }
                    // 加粗的那几段都在那一句里（否则画不出粗体）。
                    for b in reply.bold where !reply.say.contains(b) { Issue.record("加粗那段不在句子里：\(fixture.rawValue) \(lang) \(b)") }
                }
            }
        }
    }

    @Test func repliesCarryTheRightStripAndDestination() {
        let zh = "zh-Hans"
        // 订阅到哪天（稿图 112 第一条去处条）。
        let status = Copy.reply(.status, snapshot: SubscriptionFixture.active.snapshot, lang: zh)
        #expect(status.strip?.title == "订阅 · Smart Tally 月付")
        #expect(status.strip?.sub == "下次 12.01 · £2.99 · 取消、恢复购买都在这页")
        #expect(status.strip?.destination == .subscription)
        // 没订的人问到哪天：S2b 那句（订阅只管掌柜联网）+ 去订阅页，小字是价钱（取快照里的；价钱没取到就不写数）。
        let never = Copy.reply(.status, snapshot: SubscriptionFixture.never.snapshot, lang: zh)
        #expect(never.bold == ["订阅只管掌柜联网"])
        #expect(never.strip?.destination == .paywall)
        #expect(never.strip?.sub == "£2.99 / 月 · 首月免费")
        let offline = Copy.reply(.status, snapshot: SubscriptionFixture.offline.snapshot, lang: zh)
        #expect(offline.strip?.sub == nil)
        #expect(offline.say == "订阅只管掌柜联网；不订也行，记账、收摊、账本照常，掌柜用手机自带的。")
        // 到期 / 退款：去订阅页（111 上就有「续上」和「恢复购买」）。
        let back = Copy.reply(.status, snapshot: SubscriptionFixture.expired.snapshot, lang: zh)
        #expect(back.strip?.sub == "续上、恢复购买都在这页")
        #expect(back.strip?.destination == .paywall)
        // 没扣成的两档：去处条的小字用 S1 那句（S2b 的英文是 "Payment failed · …"，failed 是掌柜的禁词）。
        for fixture in [SubscriptionFixture.grace, .retry] {
            let r = Copy.reply(.status, snapshot: fixture.snapshot, lang: zh)
            #expect(r.strip?.sub == "更新付款方式在这页")
            #expect(r.strip?.destination == .subscription)
            #expect(Copy.reply(.status, snapshot: fixture.snapshot, lang: "en").strip?.sub == "update your payment method here")
        }
        let cancelled = Copy.reply(.status, snapshot: SubscriptionFixture.cancelled.snapshot, lang: zh)
        #expect(cancelled.strip?.sub == "能联网到 12.01 · 继续订、恢复购买都在这页")

        // 怎么取消（新稿 112 第二句原字）。
        let cancel = Copy.reply(.cancel, snapshot: SubscriptionFixture.active.snapshot, lang: zh)
        #expect(cancel.say == "取消要在 Apple 那边按，我带你到门口，一步就到。取消了我照样联网到 12.01；之后用手机自带的，记账照常。")
        #expect(cancel.bold == ["照样联网到 12.01"])
        #expect(cancel.strip?.title == "订阅 › 取消订阅")
        #expect(cancel.strip?.sub == "开的是 Apple 的弹层 · 我替你按不了")
        #expect(cancel.strip?.destination == .cancel)
        #expect(cancel.say.contains("账本能看") == false)                  // 「到期只读」的旧说法不在了
        let cancelEn = Copy.reply(.cancel, snapshot: SubscriptionFixture.active.snapshot, lang: "en")
        #expect(cancelEn.say == "You cancel on Apple's side; I'll take you to the door, one step. After that I stay online until 1 Dec; then I go on-device, and logging works as usual.")
        // 已经取消的：照实说，不再带去取消。
        let already = Copy.reply(.cancel, snapshot: SubscriptionFixture.cancelled.snapshot, lang: zh)
        #expect(already.say == "已经取消了，能联网到 12.01，之后不扣钱。")
        #expect(already.strip?.destination == .subscription)
        // 没在订：没有可取消的；去处条去设置 › 订阅看状态（S2b 有这一条、S1 没有 ⇒ 补齐）。
        for fixture in [SubscriptionFixture.never, .expired, .revoked] {
            let none = Copy.reply(.cancel, snapshot: fixture.snapshot, lang: zh)
            #expect(none.say == "现在没有在续的订阅，不用取消，也不会扣钱。")
            #expect(none.strip?.sub == "订阅的状态、恢复购买都在这页")
            #expect(none.strip?.destination == .subscription)
        }

        // 怎么订阅：没订的人同「到哪天」那句、带去订阅页；已经订着（含苹果还在重试的）照实说现在的状态。
        let how = Copy.reply(.howTo, snapshot: SubscriptionFixture.never.snapshot, lang: zh)
        #expect(how.say == "订阅只管掌柜联网；不订也行，记账、收摊、账本照常，掌柜用手机自带的。每月 £2.99，首月免费，随时能取消。")
        #expect(how.strip?.destination == .paywall)
        #expect(how.strip?.sub == "£2.99 / 月 · 首月免费")
        let howSubscribed = Copy.reply(.howTo, snapshot: SubscriptionFixture.active.snapshot, lang: zh)
        #expect(howSubscribed.say == Copy.reply(.status, snapshot: SubscriptionFixture.active.snapshot, lang: zh).say)
        #expect(howSubscribed.ask == .howTo)
        #expect(howSubscribed.strip?.destination == .subscription)
        #expect(Copy.reply(.howTo, snapshot: SubscriptionFixture.retry.snapshot, lang: zh).strip?.destination == .subscription)
        #expect(Copy.reply(.howTo, snapshot: SubscriptionFixture.expired.snapshot, lang: zh).strip?.sub == "£2.99 / 月")   // 首月免费用过了：不许诺

        // 优惠码（§3.19「掌柜」那一条）：不收码，带去苹果那一层的入口。
        let code = Copy.reply(.promoCode, snapshot: SubscriptionFixture.never.snapshot, lang: zh)
        #expect(code.say == "码得在 Apple 那一层输，我带你过去。")
        #expect(code.strip?.destination == .redeem(entitled: false))
        #expect(Copy.reply(.promoCode, snapshot: SubscriptionFixture.active.snapshot, lang: zh).strip?.destination == .redeem(entitled: true))

        // 别家的订阅（稿图 112 第三句，加粗照稿图）。
        let other = Copy.reply(.otherService(name: "Netflix", bill: netflix), snapshot: SubscriptionFixture.active.snapshot, lang: zh)
        #expect(other.say == "Netflix 得去它自己那儿取消，我够不着。我能做的是停掉这条固定账单，以后不再自动打小票。")
        #expect(other.bold == ["停掉这条固定账单"])
        #expect(other.strip?.title == "固定账单 · Netflix £15.99")
        #expect(other.strip?.sub == "每月 6 号 · 在这页点「停掉」")
        #expect(other.strip?.destination == .bill(netflix.id))
        let otherEn = Copy.reply(.otherService(name: "Netflix", bill: netflix), snapshot: SubscriptionFixture.active.snapshot, lang: "en")
        #expect(otherEn.strip?.sub == "6th of each month · tap \"Pause\" on that page")

        // 去处条点了去哪（S4 接线）：设置 › 订阅 / 同一页并开苹果的管理订阅弹层 / 订阅页 / 那条固定账单。
        #expect(KeeperSubscriptionLinks.target(.subscription) == .route(.subscription(.manage), channel: .keeper))
        #expect(KeeperSubscriptionLinks.target(.cancel) == .route(.subscription(.cancel), channel: .keeper))
        #expect(KeeperSubscriptionLinks.target(.paywall) == .route(.paywall(.link), channel: .keeper))
        #expect(KeeperSubscriptionLinks.target(.redeem(entitled: false)) == .route(.paywall(.link), channel: .keeper))
        #expect(KeeperSubscriptionLinks.target(.redeem(entitled: true)) == .route(.subscription(.manage), channel: .keeper))
        #expect(KeeperSubscriptionLinks.target(.bill(netflix.id)) == .route(.bill(netflix.id), channel: nil))
    }

    // MARK: - 两个大脑都答得了，都不联网

    /// 第四轮 W14 第四件（RULINGS H4-105）：联网时订阅同钱庄、只留 App 印出来的那一句（「订阅到哪天」）由规则答；
    /// 「怎么取消订阅」联网时交工具循环（改前两个大脑都由规则答），没联网照旧由规则答。
    @Test func bothBrainsAnswerFromTheSnapshotWithoutAnyRequest() async throws {
        for consent in [AssistantConsent.granted, .declined] {
            let w = try F5World(consent: consent, deviceReady: false, steps: [ScriptedAssistantTransport.text("工具循环答的一句。")])
            w.conversation.cloudEngine.subscriptionReader = { SubscriptionFixture.active.snapshot }
            w.conversation.deviceEngine.subscriptionReader = { SubscriptionFixture.active.snapshot }
            let before = w.digest
            let turn = await w.say("订阅到哪天")
            #expect(turn.say == KeeperSay("订阅中，下次 12.01 扣 £2.99；到现在一共付了 £8.97。", bold: ["下次 12.01 扣 £2.99"]))
            #expect(turn.blockNames == ["gostrip"])
            #expect(w.transport.requests.isEmpty)                         // 不经过 Claude
            #expect(w.device.calls.isEmpty)                               // 也不碰端侧模型
            #expect(w.digest == before)                                   // 展示而已，库没变
            let cancel = await w.say("怎么取消订阅")
            if consent == .granted {
                #expect(cancel.say?.text == "工具循环答的一句。")
                #expect(w.transport.requests.map(\.route) == [.tools])
            } else {
                #expect(cancel.say?.text.hasPrefix("取消要在 Apple 那边按") == true)
                #expect(w.transport.requests.isEmpty)
            }
        }
    }

    @Test func netflixGoesToTheFixedBillFromTheLedger() async throws {
        let w = try F5World(consent: .declined, deviceReady: false, steps: [])
        let bill = try #require(BillsEngine.groups(context: w.context).running.first { $0.merchant == "Netflix" })
        let turn = await w.say("把 Netflix 的订阅取消")
        #expect(turn.say?.text == "Netflix 得去它自己那儿取消，我够不着。我能做的是停掉这条固定账单，以后不再自动打小票。")
        var target: KeeperLinkTarget?
        for block in turn.blocks { if case .gostrip(let strip) = block { target = strip.target } }
        #expect(target == .route(.bill(bill.id), channel: nil))
        #expect(bill.isActive)                                            // 掌柜没替你停：只带路
        #expect(w.transport.requests.isEmpty)
    }

    @Test func shopSentencesStillTakeTheOldRoad() async throws {
        // 「订阅花了多少」照旧是问账（答案卡），不是订阅的规则。
        let w = try F5World(consent: .declined, deviceReady: true, steps: [])
        let turn = await w.say("这个月订阅花了多少")
        #expect(turn.blockNames.contains("gostrip") == false)
        #expect(turn.say?.text.hasPrefix("订阅中") != true)
    }
}
