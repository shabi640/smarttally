//
//  S1LedgerReminderTests.swift
//  financeTests · v7 第三轮 · 单元 S1 —— 把月费记进订阅铺（F8-37）、快到日子的那条通知（稿图 109）、到期纸条每次到期一次（F8-36、45）、
//  「删掉全部数据」时清订阅的本机偏好
//
//  · 月费：首月 £0 不打；真的扣了钱照实际扣的数打（优惠价照实）、记在扣款那天、进订阅铺；一笔只打一次；关着的那几笔之后也不补；
//    旧扣款不补；家人共享、退了的不打；扣款没成时最新那一笔先不看；`BillsEngine.runDue` 不替那条账单打；撤销之后不再补打。
//  · 固定账单里那一条：订着而且会自动续才有，金额 = 下一次要扣的数，下一张 = 下一次扣款那天；开关是唯一的真相；
//    用户自己在固定账单里把它删了 / 停了 = 把开关关掉，不再补回来（RULINGS F9-60，S4）。
//  · 苹果退了哪一笔，那一张自动撤掉：回执撤销、谁撤的 = 自动；开关关着也撤；用户自己撤过 / 删过的不动（RULINGS F9-59，S4）。
//  · 通知：首月免费结束前 3 天 / 优惠价回到原价前 3 天的上午 10 点，标识不变（只提醒一次）；已取消的不发。
//  每条都用自己的内存库、只在内存里的偏好与记号，⛔ 不碰 App Group、不排真的通知。
//

import Testing
import Foundation
import SwiftData
import UserNotifications
@testable import finance

@Suite(.v7Serial) @MainActor
struct S1LedgerReminderTests {

    typealias F = SubscriptionFixtures

    @MainActor
    struct World {
        let container: ModelContainer
        let context: ModelContext
        let prefs = SubscriptionPrefs(defaults: nil)
        let state: SubscriptionLedgerState

        init(state: SubscriptionLedgerState? = nil) throws {
            MockupFixture.apply(settings: ())
            container = try SharedModelContainer.makeInMemoryContainer()
            context = ModelContext(container)
            try MockupFixture.seed(into: context, lang: "zh-Hans")
            self.state = state ?? SubscriptionLedgerState(defaults: nil)
        }

        @discardableResult
        func sync(_ snapshot: SubscriptionSnapshot, now: Date) -> [ChangeRecord] {
            SubscriptionLedger.sync(snapshot: snapshot, prefs: prefs, state: state, context: context, now: now, lang: "zh-Hans")
        }

        var bill: RecurringTemplate? { state.billID.flatMap { BillsEngine.bill(id: $0, context: context) } }
        /// 订阅铺里叫「Smart Tally 月付」的小票，旧 → 新。
        var feeReceipts: [Transaction] {
            ((try? context.fetch(FetchDescriptor<Transaction>())) ?? [])
                .filter { $0.merchant == "Smart Tally 月付" }.sorted { $0.date < $1.date }
        }
        var feeBills: [RecurringTemplate] { BillsEngine.all(context: context).filter { $0.merchant == "Smart Tally 月付" } }
        var recordCount: Int { ((try? context.fetch(FetchDescriptor<ChangeRecord>())) ?? []).count }
    }

    /// 新来的人订上之后一期一期往下走：第 0 期 = 首月免费（11.01–12.01），之后每月 1 号扣一笔。`prices[n]` = 第 n+1 期扣的数。
    private func subscriber(after renewals: Int, prices: [String] = [], state: SubscriptionState = .active) -> SubscriptionSnapshot {
        var s = SubscriptionFixture.trial.snapshot
        guard renewals > 0 else { return s }
        let cal = StreetClock.calendar
        let first = F.day(2026, 12, 1)
        s.state = state
        for n in 0..<renewals {
            let date = cal.date(byAdding: .month, value: n, to: first)!
            let price = F.money(n < prices.count ? prices[n] : "2.99")
            s.charges.insert(SubscriptionCharge(id: "tx-\(n + 2)", date: date, kind: .standard, amount: price), at: 0)
        }
        let start = cal.date(byAdding: .month, value: renewals - 1, to: first)!
        let end = cal.date(byAdding: .month, value: renewals, to: first)!
        s.period = SubscriptionPeriod(start: start, end: end, kind: .standard, paid: s.charges[0].amount)
        s.nextCharge = SubscriptionUpcomingCharge(date: end, price: F.price)
        s.totalPaid = SubscriptionSnapshotBuilder.total(of: s.charges) { amount, code in
            STMoney.exact(NSDecimalNumber(decimal: amount).doubleValue, code)
        }
        return s
    }

    // MARK: - 月费记账

    @Test func freeMonthPrintsNothingButTheBillAppears() throws {
        let w = try World()
        let records = w.recordCount
        w.sync(.notLoadedReady, now: F.day(2026, 10, 30))                 // 这台手机第一次跑到这里：还没订
        #expect(w.bill == nil)
        let made = w.sync(SubscriptionFixture.trial.snapshot, now: F.day(2026, 11, 1))
        #expect(made.isEmpty)                                             // 首月 £0 不打
        #expect(w.feeReceipts.isEmpty)
        let bill = try #require(w.bill)                                   // 固定账单里多了一条（稿图 101：12.01 起每月 1 号自动打一张 £2.99）
        #expect(bill.merchant == "Smart Tally 月付")
        #expect(bill.amount == 2.99)
        #expect(bill.currency == "GBP")
        #expect(bill.nextDueDate == F.day(2026, 12, 1))
        #expect(bill.anchorDay == 1)
        #expect(bill.categoryName == "Subs")
        #expect(bill.isActive)
        #expect(bill.askFirst == false)
        #expect(w.recordCount == records)                                 // 建这一条不记回执
        #expect(w.state.seen == ["2000000000000001"])
    }

    @Test func eachRealChargePrintsOneReceiptOnItsDay() throws {
        let w = try World()
        w.sync(SubscriptionFixture.trial.snapshot, now: F.day(2026, 11, 1))
        let made = w.sync(subscriber(after: 1), now: F.day(2026, 12, 1).addingTimeInterval(600))
        #expect(made.count == 1)
        let receipt = try #require(w.feeReceipts.first)
        #expect(w.feeReceipts.count == 1)
        #expect(receipt.amount == 2.99)
        #expect(receipt.currencyCode == "GBP")
        #expect(receipt.date == F.day(2026, 12, 1))                       // 记在扣款那天
        #expect(receipt.category == "Subs")                               // 进订阅铺
        #expect(receipt.source == ReceiptSource.bill)
        #expect(receipt.billID == w.state.billID)
        #expect(made[0].changeKind == .postBill)                          // 和固定账单自动打的同一种回执，能撤销
        #expect(made[0].undoable)
        #expect(made[0].titleZh == "自动打了 Smart Tally 月付 £2.99")
        #expect(w.bill?.nextDueDate == F.day(2027, 1, 1))                 // 下一张跟着下一次扣款走
        // 同一张快照再来一遍：什么都不做。
        #expect(w.sync(subscriber(after: 1), now: F.day(2026, 12, 2)).isEmpty)
        #expect(w.feeReceipts.count == 1)
        // 再续两期（中间没打开过 App）：补两张，各记在各自那天。
        #expect(w.sync(subscriber(after: 3), now: F.day(2027, 2, 3)).count == 2)
        #expect(w.feeReceipts.map(\.date) == [F.day(2026, 12, 1), F.day(2027, 1, 1), F.day(2027, 2, 1)])
        #expect(w.feeBills.count == 1)
    }

    @Test func offerPriceIsRecordedAsCharged() throws {
        let w = try World()
        w.sync(SubscriptionFixture.trial.snapshot, now: F.day(2026, 11, 1))
        var s = subscriber(after: 2, prices: ["1.49", "1.49"])
        s.nextCharge = SubscriptionUpcomingCharge(date: F.day(2027, 2, 1), price: F.offerPrice)
        w.sync(s, now: F.day(2027, 1, 2))
        #expect(w.feeReceipts.map(\.amount) == [1.49, 1.49])              // 扣多少记多少
        #expect(w.bill?.amount == 1.49)                                   // 那条账单的数 = 下一次要扣的数
        // 回到原价。
        w.sync(subscriber(after: 3, prices: ["1.49", "1.49", "2.99"]), now: F.day(2027, 2, 2))
        #expect(w.feeReceipts.map(\.amount) == [1.49, 1.49, 2.99])
        #expect(w.bill?.amount == 2.99)
    }

    @Test func switchedOffMeansNoBillNoReceiptsAndNoBackfill() throws {
        let w = try World()
        w.sync(SubscriptionFixture.trial.snapshot, now: F.day(2026, 11, 1))
        #expect(w.prefs.ledgerFeeOn)                                      // 订阅了之后默认开
        w.prefs.setLedgerFee(false)
        w.sync(subscriber(after: 1), now: F.day(2026, 12, 1).addingTimeInterval(600))
        #expect(w.bill == nil)                                            // 关了：那一条拿掉
        #expect(w.feeBills.isEmpty)
        #expect(w.feeReceipts.isEmpty)
        // 再打开：账单回来；关着时扣的那一笔不补。
        w.prefs.setLedgerFee(true)
        w.sync(subscriber(after: 1), now: F.day(2026, 12, 10))
        #expect(w.bill != nil)
        #expect(w.feeReceipts.isEmpty)
        // 之后的照打。
        w.sync(subscriber(after: 2), now: F.day(2027, 1, 1).addingTimeInterval(600))
        #expect(w.feeReceipts.map(\.date) == [F.day(2027, 1, 1)])
    }

    @Test func oldChargesFromBeforeThisPhoneAreNotBackfilled() throws {
        // 换机 / 重装后恢复购买：08.01 起订了三个月，这台手机 11.24 第一次看到。旧的三笔不补，之后的照打。
        let w = try World()
        #expect(w.sync(SubscriptionFixture.active.snapshot, now: F.day(2026, 11, 24)).isEmpty)
        #expect(w.feeReceipts.isEmpty)
        #expect(w.bill?.nextDueDate == F.day(2026, 12, 1))
        var next = SubscriptionFixture.active.snapshot
        next.charges.insert(SubscriptionCharge(id: "tx-new", date: F.day(2026, 12, 1), kind: .standard, amount: F.price), at: 0)
        next.nextCharge = SubscriptionUpcomingCharge(date: F.day(2027, 1, 1), price: F.price)
        #expect(w.sync(next, now: F.day(2026, 12, 1).addingTimeInterval(60)).count == 1)
        #expect(w.feeReceipts.map(\.date) == [F.day(2026, 12, 1)])
    }

    @Test func familyRefundedAndPricelessChargesAreNeverPrinted() throws {
        // 家人共享的成员：钱不是他付的。
        let family = try World()
        family.sync(SubscriptionFixture.trial.snapshot, now: F.day(2026, 11, 1))
        var shared = subscriber(after: 1)
        shared.isFamilyShared = true
        family.sync(shared, now: F.day(2026, 12, 2))
        #expect(family.feeReceipts.isEmpty)
        #expect(family.bill == nil)
        // 退了的那一笔、没给价钱的那一笔。
        let w = try World()
        w.sync(SubscriptionFixture.trial.snapshot, now: F.day(2026, 11, 1))
        var s = subscriber(after: 2)
        s.charges[1].refunded = true                                      // 12.01 那笔退了
        s.charges[0].amount = nil                                         // 01.01 那笔没给价钱
        w.sync(s, now: F.day(2027, 1, 2))
        #expect(w.feeReceipts.isEmpty)
        #expect(SubscriptionLedger.shouldPost(SubscriptionCharge(id: "x", date: F.day(2026, 12, 1), kind: .freeTrial, amount: F.free),
                                              snapshot: s, on: true, since: F.day(2026, 11, 1)) == false)   // £0 不打
    }

    @Test func aFailedChargeIsHeldUntilTheStateIsGoodAgain() throws {
        // 本机 SKTestSession 的形状：扣款没成时就造出了那一笔。先不看；状态回到订着再记。
        let w = try World()
        w.sync(SubscriptionFixture.trial.snapshot, now: F.day(2026, 11, 1))
        var grace = subscriber(after: 1, state: .gracePeriod)
        grace.graceUntil = F.day(2026, 12, 17)
        w.sync(grace, now: F.day(2026, 12, 2))
        #expect(w.feeReceipts.isEmpty)
        #expect(w.state.seen.contains("tx-2") == false)
        var retry = subscriber(after: 1, state: .billingRetry)
        retry.lapse = SubscriptionLapse(periodEnd: F.day(2026, 12, 1), date: F.day(2026, 12, 17), reason: .billing)
        w.sync(retry, now: F.day(2026, 12, 18))
        #expect(w.feeReceipts.isEmpty)
        #expect(w.bill == nil)                                            // 过了宽限期：没在订，那一条拿掉
        w.sync(subscriber(after: 1), now: F.day(2026, 12, 20))            // 付款方式修好了
        #expect(w.feeReceipts.count == 1)
        #expect(w.bill != nil)
    }

    @Test func billFollowsTheSubscriptionAndTheSwitchIsTheOnlyTruth() throws {
        let w = try World()
        w.sync(SubscriptionFixture.trial.snapshot, now: F.day(2026, 11, 1))
        let first = try #require(w.bill).id
        // 取消了（不再续）：不会再扣，那一条拿掉；继续订：回来。
        w.sync(F.cancelled(from: SubscriptionFixture.trial.snapshot), now: F.day(2026, 11, 5))
        #expect(w.bill == nil)
        #expect(w.feeBills.isEmpty)
        w.sync(SubscriptionFixture.trial.snapshot, now: F.day(2026, 11, 6))
        #expect(w.bill != nil)
        #expect(w.bill?.id != first)
        // 到期 / 没订过：没有。
        w.sync(SubscriptionFixture.expired.snapshot, now: F.day(2026, 12, 3))
        #expect(w.feeBills.isEmpty)
        // RULINGS F9-60（S4）：用户自己在固定账单里把它停了 = 把开关关掉：那一条拿掉、不再补回来。
        w.sync(SubscriptionFixture.trial.snapshot, now: F.day(2026, 11, 7))
        let bill = try #require(w.bill)
        bill.isActive = false
        try w.context.save()
        w.sync(SubscriptionFixture.trial.snapshot, now: F.day(2026, 11, 8))
        #expect(w.prefs.ledgerFeeOn == false)
        #expect(w.bill == nil)
        #expect(w.feeBills.isEmpty)
        w.sync(SubscriptionFixture.trial.snapshot, now: F.day(2026, 11, 9))
        #expect(w.feeBills.isEmpty)                                       // 不补回来
        // 在设置 › 订阅把开关重新打开：下一趟才再建。
        w.prefs.setLedgerFee(true)
        w.sync(SubscriptionFixture.trial.snapshot, now: F.day(2026, 11, 10))
        #expect(w.feeBills.count == 1)
        // 删了：同样 = 关开关。
        w.context.delete(try #require(w.bill))
        try w.context.save()
        w.sync(SubscriptionFixture.trial.snapshot, now: F.day(2026, 11, 11))
        #expect(w.prefs.ledgerFeeOn == false)
        #expect(w.feeBills.isEmpty)
        #expect(w.state.billID == nil)
        // 价钱取不到：不知道扣多少，不建。
        let blind = try World()
        var noPrice = SubscriptionFixture.trial.snapshot
        noPrice.nextCharge?.price = nil
        noPrice.price = nil
        noPrice.catalog = .unreachable
        blind.sync(noPrice, now: F.day(2026, 11, 1))
        #expect(blind.feeBills.isEmpty)
    }

    @Test func runDueLeavesTheFeeBillAlone() throws {
        // `BillsEngine.runDue` 认的是 App 里那一份记号（单测宿主里它只在内存）。
        let shared = SubscriptionLedgerState.shared
        shared.reset()
        defer { shared.reset() }
        let w = try World(state: shared)
        w.sync(SubscriptionFixture.trial.snapshot, now: F.day(2026, 11, 1))
        let bill = try #require(w.bill)
        #expect(SubscriptionLedger.billID == bill.id)
        // 到日子了（12.05），苹果那边的扣款还没来：别的自动账单照打，这一条不打、日子也不推。
        try BillsEngine.runDue(context: w.context, now: F.day(2026, 12, 5))
        #expect(w.feeReceipts.isEmpty)
        #expect(bill.nextDueDate == F.day(2026, 12, 1))
        // 对照：没有那个记号，`runDue` 就会照模板的数自己打一张（这正是要挡的）。
        shared.billID = nil
        try BillsEngine.runDue(context: w.context, now: F.day(2026, 12, 5))
        #expect(w.feeReceipts.count == 1)
    }

    @Test func undoingTheReceiptDoesNotPrintItAgain() throws {
        let w = try World()
        w.sync(SubscriptionFixture.trial.snapshot, now: F.day(2026, 11, 1))
        let made = w.sync(subscriber(after: 1), now: F.day(2026, 12, 2))
        let record = try #require(made.first)
        try HistoryEngine.undo(record, context: w.context)
        #expect(w.feeReceipts.isEmpty)
        #expect(w.sync(subscriber(after: 1), now: F.day(2026, 12, 3)).isEmpty)
        #expect(w.feeReceipts.isEmpty)
    }

    // MARK: - 苹果退了哪一笔，那一张自动撤掉（RULINGS F9-59，S4）

    @Test func aRefundedChargeUndoesItsReceiptAutomatically() throws {
        let w = try World()
        w.sync(SubscriptionFixture.trial.snapshot, now: F.day(2026, 11, 1))
        let made = w.sync(subscriber(after: 2), now: F.day(2027, 1, 2))
        #expect(made.count == 2)
        #expect(w.feeReceipts.map(\.date) == [F.day(2026, 12, 1), F.day(2027, 1, 1)])
        #expect(w.state.posted.count == 2)
        // 01.01 那笔退了（开关关着也撤：那张是当初开着时打的）。
        w.prefs.setLedgerFee(false)
        var refunded = subscriber(after: 2)
        refunded.charges[0].refunded = true
        let undone = w.sync(refunded, now: F.day(2027, 1, 5))
        #expect(undone.count == 1)
        let auto = try #require(undone.first)
        #expect(auto.changeKind == .undo)
        #expect(auto.actor == ChangeActor.auto.rawValue)                 // 52 屏上记的是「自动」
        #expect(auto.titleZh == "撤销了 自动打了 Smart Tally 月付 £2.99")
        #expect(w.feeReceipts.map(\.date) == [F.day(2026, 12, 1)])       // 只撤退了的那一张
        let original = try #require(made.last)
        #expect(original.undoneAt != nil)
        #expect(w.state.posted.keys.sorted() == ["tx-2"])
        // 同一张快照再来一遍：什么都不做（每一笔只办一次）。
        #expect(w.sync(refunded, now: F.day(2027, 1, 6)).isEmpty)
        #expect(w.feeReceipts.count == 1)
    }

    @Test func aRefundLeavesReceiptsTheUserAlreadyHandledAlone() throws {
        // 用户自己先撤了那一张：退款来了不再动（不会撤一张已经不在的、也不报错）。
        let w = try World()
        w.sync(SubscriptionFixture.trial.snapshot, now: F.day(2026, 11, 1))
        let made = w.sync(subscriber(after: 2), now: F.day(2027, 1, 2))
        try HistoryEngine.undo(try #require(made.last), context: w.context)
        let records = w.recordCount
        var refunded = subscriber(after: 2)
        refunded.charges[0].refunded = true
        #expect(w.sync(refunded, now: F.day(2027, 1, 5)).isEmpty)
        #expect(w.recordCount == records)                                 // 没有多记回执
        #expect(w.state.posted["tx-3"] == nil)                            // 办过了，不再试
        // 用户把那一张直接删了（不是撤销回执）：同样不动。
        let w2 = try World()
        w2.sync(SubscriptionFixture.trial.snapshot, now: F.day(2026, 11, 1))
        w2.sync(subscriber(after: 1), now: F.day(2026, 12, 2))
        let receipt = try #require(w2.feeReceipts.first)
        w2.context.delete(receipt)
        try w2.context.save()
        var gone = subscriber(after: 1)
        gone.charges[0].refunded = true
        #expect(w2.sync(gone, now: F.day(2026, 12, 9)).isEmpty)
        #expect(w2.state.posted.isEmpty)
    }

    // MARK: - 快到日子的那条通知（稿图 109）

    private func fire(_ request: UNNotificationRequest?) -> DateComponents? {
        (request?.trigger as? UNCalendarNotificationTrigger)?.dateComponents
    }

    @Test func freeMonthEndingNotification() throws {
        let trial = SubscriptionFixture.trial.snapshot
        let request = try #require(NotificationEngine.subscriptionReminderRequest(trial, now: F.day(2026, 11, 1), lang: "zh-Hans"))
        let reminder = try #require(trial.reminder)
        #expect(request.identifier == reminder.id)
        #expect(request.identifier.hasPrefix(NotificationEngine.subscriptionPrefix))
        let comps = try #require(fire(request))
        #expect([comps.year, comps.month, comps.day, comps.hour, comps.minute] == [2026, 11, 28, 10, 0])   // 前 3 天的上午 10 点
        #expect(request.content.title == "掌柜联网 · 首月免费还剩 3 天")            // 新稿 109（S4）
        #expect(request.content.body == "12 月 1 日起每月 £2.99，自动续。什么都不做就接着联网；不想续，最晚 11 月 30 日取消，一分钱不扣。")
        #expect(request.content.categoryIdentifier == NotificationEngine.subscriptionCategory)
        let en = try #require(NotificationEngine.subscriptionReminderRequest(trial, now: F.day(2026, 11, 1), lang: "en"))
        #expect(en.content.title == "Keeper online: 3 days of your free month left")
        // 英文日子照稿图 109 的英文（i18n-en-6：`From ${n[1]} ${M(n[0])}` = "1 Dec"）；S4 合线后字只有 `SubscriptionReminderCopy` 一份。
        #expect(en.content.body == "From 1 Dec it's £2.99 a month, renewing automatically. Do nothing to stay online; to stop, cancel by 30 Nov and pay nothing.")
        // 只提醒这一次：标识不变（重排只会顶替）；钟点一过就不再排。
        #expect(NotificationEngine.subscriptionReminderRequest(trial, now: F.day(2026, 11, 20), lang: "zh-Hans")?.identifier == request.identifier)
        let justAfter = StreetClock.calendar.date(bySettingHour: 10, minute: 0, second: 1, of: F.day(2026, 11, 28))!
        #expect(NotificationEngine.subscriptionReminderRequest(trial, now: justAfter) == nil)
        // 两个钮：管理订阅 / 知道了。
        let category = NotificationEngine.subscriptionCategoryDefinition(lang: "zh-Hans")
        #expect(category.actions.map(\.title) == ["管理订阅", "知道了"])
        #expect(category.actions.map(\.identifier) == [NotificationEngine.actionManageSubscription, NotificationEngine.actionGotIt])
        #expect(NotificationEngine.subscriptionCategoryDefinition(lang: "en").actions.map(\.title) == ["Manage", "Got it"])
    }

    @Test func offerEndingNotificationAndTheOnesThatAreNotSent() throws {
        // 优惠价回到原价前 3 天（稿图 125：03.01 回到原价，02.26 提醒）。
        let promo = SubscriptionFixture.promo.snapshot
        let request = try #require(NotificationEngine.subscriptionReminderRequest(promo, now: F.day(2026, 11, 24), lang: "zh-Hans"))
        let comps = try #require(fire(request))
        #expect([comps.year, comps.month, comps.day, comps.hour] == [2027, 2, 26, 10])
        #expect(request.content.title == "优惠价还剩 3 天")
        #expect(request.content.body == "3 月 1 日起回到每月 £2.99，自动续。不想续，最晚 2 月 28 日取消。")
        #expect(request.identifier != SubscriptionFixture.trial.snapshot.reminder?.id)
        // 不发的：已取消的快到期（只有街上的纸条）、平常订着的、没在订的、家人共享的成员、价钱给不出的。
        let now = F.day(2026, 11, 1)
        #expect(SubscriptionFixture.cancelled.snapshot.reminder?.kind == .accessEnding)
        #expect(NotificationEngine.subscriptionReminderRequest(SubscriptionFixture.cancelled.snapshot, now: now) == nil)
        for fixture in [SubscriptionFixture.active, .never, .expired, .revoked, .grace, .retry, .offline] {
            #expect(NotificationEngine.subscriptionReminderRequest(fixture.snapshot, now: now) == nil)
        }
        var family = SubscriptionFixture.trial.snapshot
        family.isFamilyShared = true
        #expect(NotificationEngine.subscriptionReminderRequest(family, now: now) == nil)
        var blind = SubscriptionFixture.trial.snapshot
        blind.nextCharge?.price = nil
        blind.price = nil
        #expect(NotificationEngine.subscriptionReminderRequest(blind, now: now) == nil)
        // 免费期里取消了：通知撤掉（算出来就是 nil）。
        #expect(NotificationEngine.subscriptionReminderRequest(F.cancelled(from: SubscriptionFixture.trial.snapshot), now: now) == nil)
    }

    // MARK: - 到期纸条：每次到期一次（F8-36、45）

    @Test func lapseNoteOncePerLapseAcrossRealShapes() {
        let service = ScriptedSubscriptionService(.active)
        let center = SubscriptionCenter(service: service)
        #expect(center.lapseNote == nil)
        service.show(.expired)                                            // 12.01 到期
        #expect(center.lapseNote?.date == F.day(2026, 12, 1))
        center.dismissLapseNote()                                         // 叉掉
        #expect(center.lapseNote == nil)
        service.show(.retry)                                              // 同一期的别的样子：还是那一次，不再出
        #expect(center.lapseNote == nil)
        service.show(.active)                                             // 重新订上
        #expect(center.lapseNote == nil)
        var again = SubscriptionFixture.expired.snapshot                  // 再到期（01.15）：新的一次
        again.lapse = SubscriptionLapse(periodEnd: F.day(2027, 1, 15), date: F.day(2027, 1, 15), reason: .cancelled)
        service.set(again)
        #expect(center.lapseNote?.date == F.day(2027, 1, 15))
    }

    // MARK: - 删掉全部数据：订阅的本机偏好一并清掉

    @Test func resetLocalStateForgetsEverythingKeptOnThisPhone() {
        let suite = "s1.reset.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let service = ScriptedSubscriptionService(.expired)
        let center = SubscriptionCenter(service: service, prefs: SubscriptionPrefs(defaults: defaults))
        let ledger = SubscriptionLedgerState(defaults: defaults)
        center.prefs.setLedgerFee(false)
        center.dismissLapseNote()
        ledger.billID = UUID()
        ledger.seen = ["a", "b"]
        ledger.since = F.day(2026, 11, 1)
        ledger.posted = ["a": UUID().uuidString]                          // S4：打过小票的那几笔（退款时撤哪一条）
        #expect(center.lapseNote == nil)
        #expect(defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix("v7.sub.") }.count == 6)

        SubscriptionRuntime.resetLocalState(center: center, ledger: ledger)

        #expect(center.prefs.ledgerFeeOn)                                 // 回到默认开
        #expect(center.lapseNote != nil)                                  // 叉掉过的那一次忘掉了
        #expect(ledger.billID == nil)
        #expect(ledger.seen.isEmpty)
        #expect(ledger.since == nil)
        #expect(ledger.posted.isEmpty)
        #expect(defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix("v7.sub.") }.isEmpty)
        #expect(service.snapshot.state == .expired)                       // 订阅本身不动（它在苹果那边）
        #expect(service.calls.isEmpty)
    }
}

private extension SubscriptionSnapshot {
    /// 取过一遍、没订过。
    static var notLoadedReady: SubscriptionSnapshot { SubscriptionFixture.never.snapshot }
}
