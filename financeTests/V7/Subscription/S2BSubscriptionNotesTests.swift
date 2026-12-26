//
//  S2BSubscriptionNotesTests.swift
//  financeTests · v7 第三轮 · 单元 S2b —— 订阅散在别的页上的那几处
//
//  · 设置第一行（稿图 16 / 144）九种状态的字与右边的字；「掌柜联网」那一行五种状态（145）；
//  · 街上的纸条 / 通知的字（稿图 108 / 109）：三种提醒、还剩几天跟着钟走；
//  · 到期后掌柜页上的纸条（110 / 129 / 130）：三种原因的字与去处；**出一次、叉掉不再出、新的一次到期再出**（F8-36、45）；
//  · 问掌柜订阅的事（稿图 112）：S4 合线后答句与去处只有一套（`KeeperSubscriptionCopy`，S1 的套件钉逐字）；这里钉摆进会话流
//    （一句话带加粗 + 一条去处条）与稿图屏 112 的三轮走的是同一条路；
//  · 去处：`SubscriptionNav`（设置 › 订阅的栈、订阅页）、路由、稿图屏注册。
//  碰全局的（`StreetClock` / `KeeperChat.shared`）用完换回去；整套 `.v7Serial`。
//  2026-11-18 所有者定（总控转述）：同意卡、订阅页、设置小字不点名，说「掌柜 AI」；关于页、帮助照旧点名。 「掌柜联网」开着那一句的收方改写「掌柜 AI」。
//

import Testing
import Foundation
import SwiftData
@testable import finance

@Suite(.v7Serial) @MainActor
struct S2BSubscriptionNotesTests {

    private let now = MockupFixture.date(2026, 11, 24, 9, 41)

    // MARK: - 设置第一行

    @Test func settingsRowInEveryState() {
        func row(_ f: SubscriptionFixture, _ lang: String = "zh-Hans") -> SubscriptionSettingsRow {
            SubscriptionSettingsRow.make(snapshot: f.snapshot, lang: lang)
        }
        // 新稿 §3.19 状态表最后一列（144 并排画的九句）：小字 ｜ 右边。点了一律去设置 › 订阅的那一档（视图里推 `.subscription(.manage)`）。
        #expect(row(.active) == SubscriptionSettingsRow(label: "Smart Tally 月付", small: "掌柜联网 · 订阅中 · 下次 12.01", value: "£2.99 / 月"))
        #expect(row(.active, "en") == SubscriptionSettingsRow(label: "Smart Tally Monthly", small: "Keeper online · active · next 12.01",
                                                              value: "£2.99 / month"))
        #expect(row(.trial) == SubscriptionSettingsRow(label: "Smart Tally 月付", small: "掌柜联网 · 首月免费到 12.01 · 之后每月 £2.99",
                                                       value: "首月免费"))
        #expect(row(.promo) == SubscriptionSettingsRow(label: "Smart Tally 月付", small: "掌柜联网 · 优惠中 · 下次 12.01 扣 £1.49",
                                                       value: "£1.49 / 月"))
        #expect(row(.cancelled) == SubscriptionSettingsRow(label: "Smart Tally 月付", small: "已取消 · 掌柜还能联网到 12.01 · 之后不扣钱",
                                                           value: "已取消"))
        #expect(row(.grace) == SubscriptionSettingsRow(label: "Smart Tally 月付", small: "12.01 的月费没扣成 · 还能联网到 12.17",
                                                       value: "没扣成", warn: true))
        #expect(row(.retry) == SubscriptionSettingsRow(label: "Smart Tally 月付", small: "月费没扣成 · 掌柜联网停了 · 更新付款方式就接上",
                                                       value: "联网停了", warn: true))
        #expect(row(.expired) == SubscriptionSettingsRow(label: "Smart Tally 月付", small: "12.01 到期了 · 掌柜用手机自带的", value: "已到期"))
        #expect(row(.revoked) == SubscriptionSettingsRow(label: "Smart Tally 月付", small: "11.01 那笔退回去了 · 掌柜用手机自带的",
                                                         value: "已退款"))
        #expect(row(.never) == SubscriptionSettingsRow(label: "Smart Tally 月付", small: "没订 · 掌柜用手机自带的 · 订了掌柜才联网",
                                                       value: "£2.99 / 月"))
        // 英文照 i18n-en-7。
        #expect(row(.trial, "en").small == "Online · free to 12.01, then £2.99")
        #expect(row(.promo, "en").small == "Online · offer · next 12.01: £1.49")
        #expect(row(.cancelled, "en").small == "Cancelled · online until 12.01")
        #expect(row(.grace, "en").small == "Fee failed 12.01 · online to 12.17")
        #expect(row(.retry, "en").small == "Fee failed · offline · update payment")
        #expect(row(.expired, "en").small == "Ended 12.01 · Keeper on-device")
        #expect(row(.revoked, "en").small == "11.01 fee refunded · Keeper on-device")
        #expect(row(.never, "en").small == "On-device · subscribe to go online")
        // 价钱没取到：不写数（F8-33）。
        #expect(row(.offline).value == nil)
        #expect(row(.offline).small == "没订 · 掌柜用手机自带的 · 订了掌柜才联网")
    }

    // MARK: - 「掌柜联网」那一行（新稿 145 五种状态）

    @Test func consentRowFiveStates() {
        typealias C = SubscriptionConsentCopy
        // 判状态：订着 · 同意了 = 开着；订着 · 自己关掉的；订着 · 还没点过同意；没订（点没点过同意都一样的小字）。
        #expect(C.state(consent: .granted, switchedOff: false, entitled: true) == .online)
        #expect(C.state(consent: .declined, switchedOff: true, entitled: true) == .switchedOff)
        #expect(C.state(consent: .declined, switchedOff: false, entitled: true) == .notAsked)
        #expect(C.state(consent: .undecided, switchedOff: false, entitled: true) == .notAsked)
        #expect(C.state(consent: .granted, switchedOff: false, entitled: false) == .needsSubscription)
        #expect(C.state(consent: .undecided, switchedOff: false, entitled: false) == .needsSubscription)
        #expect(C.state(consent: .declined, switchedOff: true, entitled: false) == .needsSubscription)
        let never = SubscriptionFixture.never.snapshot, offline = SubscriptionFixture.offline.snapshot
        // 第四轮 W7（总控照 RULINGS H3-85 推的同类）：「查到的小票」→「查到的账」/ the receipts → the records。
        // 2026-11-18 所有者定（总控转述）：同意卡、订阅页、设置小字不点名，说「掌柜 AI」；关于页、帮助照旧点名。 开着那一句的收方改写「掌柜 AI」。
        #expect(C.small(.online, snapshot: never, lang: "zh-Hans") == "开着 · 你说的话和查到的账发给掌柜 AI · 随时能关")
        #expect(C.small(.switchedOff, snapshot: never, lang: "zh-Hans") == "关着 · 掌柜用手机自带的 · 打开就联网")
        #expect(C.small(.notAsked, snapshot: never, lang: "zh-Hans") == "关着 · 打开的时候先问一次：能不能把你说的话发出去")
        #expect(C.small(.needsSubscription, snapshot: never, lang: "zh-Hans") == "联网要订阅 £2.99 / 月")
        #expect(C.small(.needsSubscription, snapshot: offline, lang: "zh-Hans") == "联网要订阅", "价钱没取到就不带数")
        #expect(C.small(.online, snapshot: never, lang: "en") == "On · what you say and the records it looks up go to Keeper AI · off any time")
        #expect(C.small(.switchedOff, snapshot: never, lang: "en") == "Off · on-device · turn on to go online")
        #expect(C.small(.notAsked, snapshot: never, lang: "en") == "Off · turning on asks once if words may be sent")
        #expect(C.small(.needsSubscription, snapshot: never, lang: "en") == "Needs a subscription · £2.99 / month")
        #expect(C.small(.needsSubscription, snapshot: offline, lang: "en") == "Needs a subscription")
    }

    // MARK: - 108 / 109 提醒

    @Test func trialReminderNoteAndNotification() throws {
        let reminder = try #require(SubscriptionFixture.trial.snapshot.reminder)
        #expect(SubFormat.md(reminder.fireDate) == "11.28")
        let at = MockupFixture.date(2026, 11, 28, 10, 5)
        let zh = SubscriptionReminderCopy.make(reminder, now: at, lang: "zh-Hans")
        #expect(zh.noteSmall == "SUBSCRIPTION · 掌柜联网 · 首月免费还剩 3 天")
        // 新稿 108 原字。
        #expect(zh.noteText == "12.01 起每月 £2.99，自动续。什么都不做就接着联网；不想续，最晚 11.30 取消，一分钱不扣。")
        #expect(zh.noteBold == ["12.01 起每月 £2.99", "最晚 11.30 取消"])
        #expect(zh.noteButton == "看订阅")
        #expect(zh.title == "掌柜联网 · 首月免费还剩 3 天")
        #expect(zh.body == "12 月 1 日起每月 £2.99，自动续。什么都不做就接着联网；不想续，最晚 11 月 30 日取消，一分钱不扣。")
        #expect(SubscriptionReminderCopy.manageAction(lang: "zh-Hans") == "管理订阅")
        #expect(SubscriptionReminderCopy.okAction(lang: "zh-Hans") == "知道了")
        let en = SubscriptionReminderCopy.make(reminder, now: at, lang: "en")
        #expect(en.noteSmall == "KEEPER ONLINE · FREE MONTH · 3 DAYS LEFT")
        #expect(en.noteText == "From 1 Dec it's £2.99 a month, auto-renewing. Do nothing to stay online; to stop, cancel by 30 Nov and pay nothing.")
        #expect(en.noteBold == ["From 1 Dec it's £2.99 a month", "cancel by 30 Nov"])
        #expect(en.title == "Keeper online: 3 days of your free month left")
        #expect(en.body == "From 1 Dec it's £2.99 a month, renewing automatically. Do nothing to stay online; to stop, cancel by 30 Nov and pay nothing.")
        #expect(SubscriptionReminderCopy.manageAction(lang: "en") == "Manage")
        #expect(SubscriptionReminderCopy.okAction(lang: "en") == "Got it")
        // 纸条挂着的三天里「还剩几天」跟着走；通知的标题恒为 3。
        let later = SubscriptionReminderCopy.make(reminder, now: MockupFixture.date(2026, 11, 30, 8, 0), lang: "zh-Hans")
        #expect(later.noteSmall == "SUBSCRIPTION · 掌柜联网 · 首月免费还剩 1 天")
        #expect(later.title == "掌柜联网 · 首月免费还剩 3 天")
        // 什么时候挂：到了 11.28 10:00、12.01 那一刻之前。
        #expect(!reminder.isShowing(now: MockupFixture.date(2026, 11, 28, 9, 59)))
        #expect(reminder.isShowing(now: at))
        #expect(!reminder.isShowing(now: MockupFixture.date(2026, 12, 1, 9, 41)))
    }

    @Test func offerAndCancelledReminders() throws {
        let offer = try #require(SubscriptionFixture.promo.snapshot.reminder)
        let zh = SubscriptionReminderCopy.make(offer, now: MockupFixture.date(2027, 2, 26, 10, 5), lang: "zh-Hans")
        #expect(zh.noteSmall == "SUBSCRIPTION · 优惠价还剩 3 天")
        // 稿图 §3.19：「03.01 起回到每月 £2.99，自动续。不想续，最晚 02.28 取消。」
        #expect(zh.noteText == "03.01 起回到每月 £2.99，自动续。不想续，最晚 02.28 取消。")
        #expect(zh.title == "优惠价还剩 3 天")
        #expect(zh.body == "3 月 1 日起回到每月 £2.99，自动续。不想续，最晚 2 月 28 日取消。")
        // 已取消的最后 3 天：不扣钱，到期只停掌柜联网。
        let ending = try #require(SubscriptionFixture.cancelled.snapshot.reminder)
        #expect(ending.kind == .accessEnding)
        let note = SubscriptionReminderCopy.make(ending, now: MockupFixture.date(2026, 11, 28, 10, 5), lang: "zh-Hans")
        #expect(note.noteSmall == "SUBSCRIPTION · 订阅还剩 3 天")
        #expect(note.noteText == "12.01 到期，之后掌柜不再联网，改用手机自带的；记账、收摊、账本照常，不再扣钱。想接着联网，到期前点「继续订」。")
        #expect(note.noteBold == ["12.01 到期"])
        // 订阅中（没优惠）、到期的：没有要提醒的事。
        #expect(SubscriptionFixture.active.snapshot.reminder == nil)
        #expect(SubscriptionFixture.expired.snapshot.reminder == nil)
    }

    // MARK: - 到期后的「续上」纸条

    @Test func lapseNoteCopyForEachReason() throws {
        // 新稿 110 / 129 / 130 的三种纸条（小字 / 正文 / 钮）。
        let expired = SubscriptionLapseCopy.make(try #require(SubscriptionFixture.expired.snapshot.lapse), lang: "zh-Hans")
        #expect(expired.small == "订阅 12.01 到期了")
        #expect(expired.text == "掌柜联网停了，现在用手机自带的，能办的少一些。记账、收摊、账本照常。")
        #expect(expired.button == "续上")
        #expect(expired.destination == .paywall)
        let retry = SubscriptionLapseCopy.make(try #require(SubscriptionFixture.retry.snapshot.lapse), lang: "zh-Hans")
        #expect(retry.small == "12.01 的月费没扣成")
        #expect(retry.text == "宽限到 12.17 也过了，掌柜联网先停，现在用手机自带的。付款方式更新好、补扣成了，就接着联网。")
        // RULINGS F9-62：钮写「去更新付款方式」，点了直接开苹果的订阅管理。
        #expect(retry.button == "去更新付款方式")
        #expect(retry.destination == .appleSheet)
        let revokedSnap = SubscriptionFixture.revoked.snapshot
        let revoked = SubscriptionLapseCopy.make(try #require(revokedSnap.lapse),
                                                 refundedCharge: revokedSnap.charges.first(where: \.refunded)?.date, lang: "zh-Hans")
        #expect(revoked.small == "订阅退款了")
        #expect(revoked.text == "Apple 把 11.01 那笔月费退回去了，掌柜联网停了，现在用手机自带的。订阅铺里那张月费小票也撤了。")
        #expect(revoked.button == "续上")
        #expect(revoked.destination == .paywall)
        // 月费开关关着（那张月费小票没打过）：不说「也撤了」。
        let quiet = SubscriptionLapseCopy.make(try #require(revokedSnap.lapse), refundedCharge: nil, feeReceiptUndone: false, lang: "zh-Hans")
        #expect(quiet.text == "Apple 把月费退回去了，掌柜联网停了，现在用手机自带的。")
        // 英文照 i18n-en-7。
        let en = SubscriptionLapseCopy.make(try #require(SubscriptionFixture.expired.snapshot.lapse), lang: "en")
        #expect(en.small == "Subscription ended 1 Dec")
        #expect(en.text == "The Keeper is offline and on-device, so it does less. Logging and the ledger work as usual.")
        #expect(en.button == "Resubscribe")
        let enRetry = SubscriptionLapseCopy.make(try #require(SubscriptionFixture.retry.snapshot.lapse), lang: "en")
        #expect(enRetry.small == "The 12.01 fee didn't go through")
        #expect(enRetry.text == "The grace period to 17 Dec has passed, so the Keeper is offline and on-device. Update your payment method; once the charge goes through it's back online.")
        #expect(enRetry.button == "Update payment method")
        let enRevoked = SubscriptionLapseCopy.make(try #require(revokedSnap.lapse),
                                                   refundedCharge: revokedSnap.charges.first(where: \.refunded)?.date, lang: "en")
        #expect(enRevoked.small == "Subscription refunded")
        #expect(enRevoked.text == "Apple refunded the 1 Nov fee, so the Keeper is offline and on-device. That fee receipt in the Subs shop was removed too.")
    }

    /// 出一次；叉掉不再出；重新订、再到期是新的一次（F8-45）。
    @Test func lapseNoteShowsOncePerLapse() throws {
        let fake = ScriptedSubscriptionService(.active)
        let center = SubscriptionCenter(service: fake)
        #expect(center.lapseNote == nil)                              // 订着：不出
        fake.show(.expired)
        let first = try #require(center.lapseNote)
        #expect(SubFormat.md(first.date) == "12.01")
        fake.show(.revoked)                                           // 同一期到期之后才退款：还是同一次
        #expect(center.lapseNote?.id == first.id)
        center.dismissLapseNote()
        #expect(center.lapseNote == nil)                              // 叉掉：这一次不再出
        fake.show(.expired)
        #expect(center.lapseNote == nil)
        fake.show(.active)                                            // 重新订上
        #expect(center.lapseNote == nil)
        var again = SubscriptionFixture.expired.snapshot             // 再到期（01.01 那一期）：新的一次
        let end = MockupFixture.date(2027, 1, 1, 9, 41)
        again.lapse = SubscriptionLapse(periodEnd: end, date: end, reason: .cancelled)
        fake.set(again)
        let second = try #require(center.lapseNote)
        #expect(second.id != first.id)
        #expect(SubscriptionLapseCopy.make(second, lang: "zh-Hans").small == "订阅 01.01 到期了")
    }

    // MARK: - 112 问掌柜订阅的事（S4 合线：答句与去处只有 `KeeperSubscriptionCopy` 一套，逐字由 S1SubscriptionRulesTests 钉）

    @Test func addPutsOneSentenceWithBoldAndOneGoStripInTheChat() {
        let chat = KeeperChat()
        let turn = SubscriptionChat.post(said: "订阅到哪天", snapshot: SubscriptionFixture.active.snapshot, lang: "zh-Hans",
                                         bills: [], at: now, chat: chat, scrollsIntoView: false)
        #expect(chat.turns.count == 1)
        #expect(turn.said == "订阅到哪天")
        #expect(turn.say == KeeperSay("订阅中，下次 12.01 扣 £2.99；到现在一共付了 £8.97。", bold: ["下次 12.01 扣 £2.99"]))
        #expect(turn.blocks.count == 1)
        guard case .gostrip(let strip)? = turn.blocks.first else {
            Issue.record("这一轮该有一条去处条")
            return
        }
        #expect(strip.title == "订阅 · Smart Tally 月付")
        #expect(strip.sub == "下次 12.01 · £2.99 · 取消、恢复购买都在这页")
        #expect(strip.target == .route(.subscription(.manage), channel: .keeper))
        // 规则不认的句子：只开那一轮，不编答句。
        let other = SubscriptionChat.post(said: "订阅铺这个月花了多少", snapshot: SubscriptionFixture.active.snapshot, lang: "zh-Hans",
                                          bills: [], at: now, chat: chat, scrollsIntoView: false)
        #expect(other.say == nil)
        #expect(other.blocks.isEmpty)
    }

    /// 稿图屏 112：三轮；三句话各走一遍规则（Netflix 那条固定账单取夹具里在跑的那一条：£15.99、每月 6 号）。
    @Test func mockup112HasThreeTurnsWithTheNetflixBill() throws {
        let world = try U7World()
        let chat = KeeperChat()
        MockupSUBB.prepareChat(context: world.ctx, lang: "zh-Hans", chat: chat, snapshot: SubscriptionFixture.active.snapshot)
        #expect(chat.turns.map(\.said) == ["订阅到哪天", "怎么取消订阅", "把 Netflix 的订阅取消"])
        #expect(chat.turns.map { KeeperFormat.clock($0.at) } == ["15:20", "15:21", "15:22"])
        #expect(chat.turns.map { $0.say?.bold ?? [] } == [["下次 12.01 扣 £2.99"], ["照样联网到 12.01"], ["停掉这条固定账单"]])
        // 新稿 112 第二句原字。
        #expect(chat.turns[1].say?.text == "取消要在 Apple 那边按，我带你到门口，一步就到。取消了我照样联网到 12.01；之后用手机自带的，记账照常。")
        guard case .gostrip(let cancel)? = chat.turns[1].blocks.first, case .gostrip(let strip)? = chat.turns.last?.blocks.first else {
            Issue.record("第二、三轮该各有一条去处条")
            return
        }
        #expect(cancel.target == .route(.subscription(.cancel), channel: .keeper))
        #expect(strip.title == "固定账单 · Netflix £15.99")
        #expect(strip.sub == "每月 6 号 · 在这页点「停掉」")
        #expect(strip.target == .route(.bill(MockupFixture.IDs.billNetflix), channel: nil))
        // 英文稿 112 的三句（i18n-en-6）同样认得出来。
        let en = KeeperChat()
        MockupSUBB.prepareChat(context: world.ctx, lang: "en", chat: en, snapshot: SubscriptionFixture.active.snapshot)
        #expect(en.turns.map { $0.blocks.count } == [1, 1, 1])
        #expect(en.turns[0].say?.text == "Active. Next charge 1 Dec: £2.99; you've paid £8.97 so far.")
    }

    // MARK: - 去处

    @Test func openManageBuildsSettingsThenSubscription() {
        let router = AppRouter(channel: .street)
        SubscriptionNav.openManage(router)
        #expect(router.channel == .keeper)
        #expect(router.path == [.settings, .subscription(.manage)])
        // 已经在设置里：只 push 一页。
        let inSettings = AppRouter(channel: .keeper)
        inSettings.push(.settings)
        SubscriptionNav.openManage(inSettings, door: .cancel)
        #expect(inSettings.path == [.settings, .subscription(.cancel)])
        // 通知上的「管理订阅」走同一处。
        let fromNotification = AppRouter(channel: .ledger)
        SubscriptionNav.openFromNotification(fromNotification)
        #expect(fromNotification.path(for: .keeper) == [.settings, .subscription(.manage)])
        #expect(STRoute.subscription(.manage).debugName == "104 · subscription.manage")
        #expect(!STRoute.subscription(.manage).showsChannelChrome)
    }

    /// 订阅页（S2a 的 99 / 111）：S4 合线后直接推到当前频道的栈上，来路记成「页面上点进来的」；不再经过契约的信号。
    @Test func openPaywallPushesThePaywallRoute() {
        let router = AppRouter(channel: .keeper)
        router.push(.settings)
        SubscriptionNav.openPaywall(router)
        #expect(router.path == [.settings, .paywall(.link)])
        SubscriptionNav.openPaywall(router)                             // 已经在订阅页上：不叠第二张
        #expect(router.path == [.settings, .paywall(.link)])
        #expect(SubscriptionCenter.shared.paywallRequest == nil)
    }

    @Test func mockupScreensAreRegisteredOnce() {
        let mine = MockupScreensSUBB.screens.map(\.id)
        for id in ["103-sub-trial", "104-sub-active", "106-sub-cancelled", "107-sub-billing", "108-trial-remind", "109-trial-notify",
                   "112-chat-sub", "125-sub-promo",
                   // 新稿 383eaeea 补的（S4）
                   "110-lapsed", "129-lapsed-billing", "130-lapsed-refund", "131-sub-retry", "132-sub-expired", "133-sub-refunded",
                   "134-sub-none", "137-chat-cloud-limits", "144-settings-sub-states", "145-settings-online-states"] {
            #expect(mine.filter { $0 == id }.count == 1, "\(id)")
        }
        #expect(Set(mine).count == mine.count)
        let all = MockupScreenRegistry.all().map(\.id)
        for id in mine { #expect(all.filter { $0 == id }.count == 1, "\(id)") }
        // 苹果自己的弹层不做（COMMON-R3 第 2 条；新稿把 110 重画成掌柜页上的到期纸条，是要做的一屏）。
        for id in ["100-pay-apple", "105-sub-apple", "122-promo-apple", "124-promo-apple-sub"] {
            #expect(!all.contains(id), "\(id)")
        }
    }
}
