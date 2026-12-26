//
//  SubscriptionLedger.swift
//  finance · v7 第三轮 · 订阅（单元 S1）·「把月费记进订阅铺」（RULINGS F8-37；稿图 §3.19 同名一节）
//
//  开关（`SubscriptionPrefs.ledgerFeeOn`，订阅了之后默认开、能关）开着时：
//  · **固定账单里有一条「Smart Tally 月付」**（订阅铺、每月扣款那一天、标「自动」）：订着而且会自动续时才有，金额 = 下一次要扣的数
//    （带上排着的优惠价），下一张 = 下一次扣款那天。它只是订阅状态的一面镜子 —— 开关是唯一的真相：开着就有，
//    关了 / 不再续了 / 没在订了就拿掉；建、改、拿掉都不记回执。
//    **用户自己在固定账单里把它删了或停了 = 把开关关掉**（RULINGS F9-60，S4）：不再补回来，之后在设置 › 订阅把开关重新打开才再建。
//  · **每次真的扣了钱打一张小票进订阅铺**：扣款记录（`SubscriptionSnapshot.charges`）里新出现一笔金额 > 0、没退的 ⇒ 照那一笔实际扣的数
//    （优惠价照实）、记在扣款那天；首月 £0 不打。一笔只打一次（按交易号记着）。走固定账单打小票的同一个口子
//    （`TransactionManager.insertBankRow` + `BankKit.commit(kind: .postBill)`，`source = "bill"`，`billID` = 那条账单），回执里能撤销。
//  · **苹果退了哪一笔，那一张自动撤掉**（RULINGS F9-59，S4）：照 `charges` 里那一笔变成「已退」来认，走回执的撤销（`HistoryEngine.undo`，
//    谁撤的记成「自动」，52 屏看得到）；开关关着也撤（那张是当初开着时打的）；用户自己已经撤过 / 删过 / 之后又改过的不动（撤不干净的不硬撤）。
//
//  和 `BillsEngine.runDue` 的分工：那条账单的小票**只由这里照实际扣款打**，`runDue` 认 `SubscriptionLedger.billID` 跳过它
//  （不然到日子它会照模板的数自己打一张 —— 扣款没成、扣的是优惠价时就不实）。
//
//  不打的几种：开关关着的那几笔（之后再打开也不补）；这台手机第一次跑到这里之前就有的旧扣款（重装 / 换机后恢复购买，账本可能已经从备份
//  里带着那几张了）；家人共享的成员（钱不是他付的）；退了的；没给价钱的。
//  扣款没成（宽限期 / 重试期）时最新那一笔先不看，等状态回到订着再说（真的 App Store 在这两档不会有新交易；本机 `SKTestSession`
//  会先造出那一笔，量到的，见 S1-NOTES）。
//

import Foundation
import SwiftData

/// 这块记在本机的四样（App Group 偏好，键带 `v7.sub.`；假实现配只在内存里的那种，⛔ 不碰用户的）。
final class SubscriptionLedgerState: @unchecked Sendable {

    static let billIDKey = "v7.sub.ledgerBillID"
    static let seenKey = "v7.sub.ledgerSeen"
    static let sinceKey = "v7.sub.ledgerSince"
    static let postedKey = "v7.sub.ledgerPosted"

    /// App 里的那一份：生产的实现配 App Group，假实现（夹具 / 单测）配只在内存里的。
    static let shared = SubscriptionLedgerState(defaults: SubscriptionLaunch.resolved == .production ? StreetSettings.defaults : nil)

    private let defaults: UserDefaults?
    private let lock = NSLock()
    private var memory: [String: Any] = [:]

    /// `defaults == nil` = 只在内存里。
    init(defaults: UserDefaults?) {
        self.defaults = defaults
    }

    private func read(_ key: String) -> Any? {
        if let defaults { return defaults.object(forKey: key) }
        lock.lock(); defer { lock.unlock() }
        return memory[key]
    }

    private func write(_ value: Any?, _ key: String) {
        if let defaults {
            if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
            return
        }
        lock.lock(); defer { lock.unlock() }
        memory[key] = value
    }

    /// 固定账单里那一条的 id；没有 = nil。
    var billID: UUID? {
        get { (read(Self.billIDKey) as? String).flatMap(UUID.init(uuidString:)) }
        set { write(newValue?.uuidString, Self.billIDKey) }
    }

    /// 看过的扣款（交易号）：打过小票的、决定不打的都在里面。
    var seen: Set<String> {
        get { Set((read(Self.seenKey) as? [String]) ?? []) }
        set { write(newValue.sorted(), Self.seenKey) }
    }

    /// 这台手机第一次跑到月费记账的时刻：那一天之前的旧扣款不补。
    var since: Date? {
        get { read(Self.sinceKey) as? Date }
        set { write(newValue, Self.sinceKey) }
    }

    /// 打过小票、还没办过退款的那几笔：交易号 → 那条回执的 id（`ChangeRecord.id`）。苹果退了其中哪一笔，照它撤那一条（F9-59）；
    /// 撤成了、或者用户自己已经动过（撤过 / 删过 / 改过）的，从这里拿掉。空 = 不存。
    var posted: [String: String] {
        get { (read(Self.postedKey) as? [String: String]) ?? [:] }
        set { write(newValue.isEmpty ? nil : newValue, Self.postedKey) }
    }

    func reset() {
        billID = nil
        write(nil, Self.seenKey)
        since = nil
        write(nil, Self.postedKey)
    }
}

@MainActor
enum SubscriptionLedger {

    /// 订阅铺（默认店 `sub`）的规范名。
    static var shopName: String {
        DefaultShops.all.first { $0.systemKey == "sub" }?.canonicalName ?? "Subs"
    }

    /// 账单和小票上的名字（稿图：「Smart Tally 月付」/ "Smart Tally Monthly"）。
    static func billName(_ lang: String) -> String { L("Smart Tally 月付", "Smart Tally Monthly", lang) }

    /// 苹果给的十进制金额 → 账本里的 Double。走十进制字面（"2.99" → 2.99）：`NSDecimalNumber.doubleValue` 直接转出来是
    /// 2.9899999999999998（本机量到的），和手记的 2.99 不是同一个数。
    nonisolated static func double(_ amount: Decimal) -> Double {
        let number = NSDecimalNumber(decimal: amount)
        return Double(number.stringValue) ?? number.doubleValue
    }

    /// 固定账单里那一条的 id（`BillsEngine.runDue` 拿它跳过：那条的小票只由这里打）。任何线程都能读。
    nonisolated static var billID: UUID? { SubscriptionLedgerState.shared.billID }

    /// 订阅铺里已经打了几张月费小票：挂在那条月费账单名下（`Transaction.billID`）、还在的（撤了 / 删了的不算）。
    /// 设置 › 订阅 104 那一行小字「已经打了 N 张」用（S4 收尾）。
    /// 夹具（`-v7Fixture mockup` 的内存库：稿图屏、实拍）不跑月费记账、库里没有那一条 ⇒ 数快照里扣过钱、没退的那几笔代替
    /// （照这里的规矩一笔正好一张；稿图 104 的夹具是 3 笔 = 稿图的「3 张」）。
    static func printedCount(snapshot s: SubscriptionSnapshot, context: ModelContext,
                             fixture: Bool = SharedModelContainer.shared.isMockupFixture,
                             state: SubscriptionLedgerState = .shared) -> Int {
        if fixture { return s.charges.filter { !$0.refunded && ($0.amount?.amount ?? 0) > 0 }.count }
        guard let id = state.billID else { return 0 }
        let target: UUID? = id
        return (try? context.fetchCount(FetchDescriptor<Transaction>(predicate: #Predicate { $0.billID == target }))) ?? 0
    }

    /// 快照 / 开关每变一次调一次（`SubscriptionRuntime`）：把固定账单里那一条对齐，把新出现的真扣款打成小票，把苹果退了的那几笔撤掉。
    /// 返回这一趟记的回执（打的 + 自动撤的那几条「撤销了 …」）。幂等：同一张快照再调一次什么都不做。
    @discardableResult
    static func sync(snapshot s: SubscriptionSnapshot, prefs: SubscriptionPrefs, state: SubscriptionLedgerState = .shared,
                     context: ModelContext, now: Date = StreetClock.now(), lang: String = AppLanguage.current) -> [ChangeRecord] {
        if state.since == nil { state.since = now }
        followUserEdits(prefs: prefs, state: state, context: context)
        syncBill(snapshot: s, on: prefs.ledgerFeeOn, state: state, context: context, lang: lang)
        let posted = postNewCharges(snapshot: s, on: prefs.ledgerFeeOn, state: state, context: context, now: now, lang: lang)
        return posted + reverseRefunded(snapshot: s, state: state, context: context)
    }

    /// 导入备份（清空再导入）之前调（`ImportEngine.importBackup`）：忘掉记着的那条账单 id（RULINGS「F10 续」：导入把那一条换掉了
    /// **不算**用户删了它，F9-60 说的是用户自己删 / 停）。导入发的 `billsChanged` 一到，`followUserEdits` 没有 id 可对、不关开关；
    /// `syncBill` 照「开着但还没有那一条」先认回库里同名的那一条（备份里带来的），没有才新建。导入没成（整体回滚）也一样：下一趟认回原来那一条。
    /// 只忘 id —— 看过的扣款（`seen`）、第一次跑的时刻（`since`）、打过小票的那几笔（`posted`）都留着：留着 `seen`，导入带回来的旧月费小票
    /// 不会被再打一遍（备份比某几笔扣款早的话，那几张导入之后就没了，也不补：宁缺不重）；`posted` 里的回执要是不在了，退款那一步自己会认出来跳过。
    nonisolated static func forgetBillBeforeImport(state: SubscriptionLedgerState = .shared) {
        state.billID = nil
    }

    /// RULINGS F9-60：用户自己在固定账单里把「Smart Tally 月付」那一条删了或停了 = 把「把月费记进订阅铺」关掉。
    /// 认法：记着那一条的 id，库里却没有了（删了）/ 还在但停着（这里从来不停它，只会拿掉）。关掉之后 `syncBill` 照「关着」办（停着的那一条也拿掉），
    /// 不再补回来；用户在设置 › 订阅把开关重新打开，下一趟才再建。
    private static func followUserEdits(prefs: SubscriptionPrefs, state: SubscriptionLedgerState, context: ModelContext) {
        guard let id = state.billID else { return }
        let bill = BillsEngine.bill(id: id, context: context)
        guard bill == nil || bill?.isActive == false else { return }
        prefs.setLedgerFee(false)
        if bill == nil { state.billID = nil }
    }

    // MARK: 固定账单里的那一条

    /// 该不该有那一条、该是什么样：开着、是自己付钱的、订着而且会自动续、知道下一次扣多少。
    static func wantedBill(snapshot s: SubscriptionSnapshot, on: Bool) -> (amount: Double, currency: String, due: Date)? {
        guard on, !s.isFamilyShared, s.cloudEntitled, s.autoRenews, let next = s.nextCharge else { return nil }
        // 下一次扣 0（排着一个免费期的优惠）时模板放标准价：模板金额不能是 0，小票反正照实际扣的打。
        let price = [next.price, s.price].compactMap { $0 }.first { $0.amount > 0 }
        guard let price else { return nil }
        return (double(price.amount), price.currencyCode, next.date)
    }

    private static func syncBill(snapshot s: SubscriptionSnapshot, on: Bool, state: SubscriptionLedgerState,
                                 context: ModelContext, lang: String) {
        var existing = state.billID.flatMap { BillsEngine.bill(id: $0, context: context) }
        guard let wanted = wantedBill(snapshot: s, on: on) else {
            if let existing {
                context.delete(existing)
                guard (try? BankKit.saveOrRollback(context)) != nil else { return }
                StreetEvents.post(.billsChanged, context: context)
            }
            state.billID = nil
            return
        }
        let day = StreetClock.calendar.component(.day, from: wanted.due)
        if existing == nil, let found = adoptable(context: context) {
            // 记着的那一条没了（导入换掉的、换机后第一次跑）而库里已经有一条：认回它，不另建（不然有两条，另一条到日子 `runDue` 照模板自己打）。
            state.billID = found.id
            existing = found
        }
        if let bill = existing {
            var changed = false
            if bill.amount != wanted.amount { bill.amount = wanted.amount; changed = true }
            if bill.currency != wanted.currency { bill.currency = wanted.currency; changed = true }
            if bill.nextDueDate != wanted.due { bill.nextDueDate = wanted.due; changed = true }
            if bill.anchorDay != day { bill.anchorDay = day; changed = true }
            // 停着的那一条走不到这里：用户停了 = 开关关了（`followUserEdits`，F9-60），上面那一支就把它拿掉了。
            if bill.askFirst { bill.askFirst = false; changed = true }
            guard changed, (try? BankKit.saveOrRollback(context)) != nil else { return }
            StreetEvents.post(.billsChanged, context: context)
            return
        }
        guard let bill = try? BillsEngine.makeTemplate(name: billName(lang), amount: wanted.amount, currency: wanted.currency, day: day,
                                                       shop: shopName, note: nil, askFirst: false, income: nil,
                                                       firstDue: wanted.due, context: context) else { return }
        guard (try? BankKit.saveOrRollback(context)) != nil else { return }
        state.billID = bill.id
        StreetEvents.post(.billsChanged, context: context)
    }

    /// 库里能认回来的那一条「Smart Tally 月付」：名字是这里建账单时用的两种写法之一、记的是支出、还开着（停着的不认 —— 认了下一趟
    /// `followUserEdits` 就会把开关关掉）。只在「开着、该有那一条、却没记着 id」时找（`syncBill`）；关着时库里同名的不碰（不删用户的东西）。
    private static func adoptable(context: ModelContext) -> RecurringTemplate? {
        let names: Set<String> = [billName("zh-Hans"), billName("en")]
        return BillsEngine.all(context: context).first { names.contains($0.merchant) && $0.isActive && $0.entryKind == nil }
    }

    // MARK: 真的扣了钱的那几笔

    /// 这一笔该不该打小票（纯判断）。
    static func shouldPost(_ charge: SubscriptionCharge, snapshot s: SubscriptionSnapshot, on: Bool, since: Date) -> Bool {
        guard on, !s.isFamilyShared, !charge.refunded, let amount = charge.amount, amount.amount > 0 else { return false }
        return charge.date >= StreetClock.calendar.startOfDay(for: since)
    }

    private static func postNewCharges(snapshot s: SubscriptionSnapshot, on: Bool, state: SubscriptionLedgerState,
                                       context: ModelContext, now: Date, lang: String) -> [ChangeRecord] {
        let since = state.since ?? now
        var seen = state.seen
        var records: [ChangeRecord] = []
        // 扣款没成的两档：最新那一笔先不看（见文件头）。
        let held = (s.state == .gracePeriod || s.state == .billingRetry) ? s.charges.first?.id : nil
        var posted = state.posted
        for charge in s.charges.reversed() where !seen.contains(charge.id) && charge.id != held {
            if shouldPost(charge, snapshot: s, on: on, since: since), let amount = charge.amount {
                guard let record = try? post(charge, amount: amount, state: state, context: context, now: now, lang: lang) else { continue }
                records.append(record)      // 没打成的不记进「看过的」，下一趟再试
                posted[charge.id] = record.id.uuidString   // 苹果之后退了这一笔，照它撤（F9-59）
            }
            seen.insert(charge.id)
        }
        if seen != state.seen { state.seen = seen }
        if posted != state.posted { state.posted = posted }
        return records
    }

    // MARK: 苹果退了的那几笔（F9-59）

    /// 打过小票的那一笔在扣款记录里变成「已退」⇒ 那条回执原样撤回去（`HistoryEngine.undo`，谁撤的 = 自动）。开关开不开都撤。
    /// 用户自己已经撤过（`.alreadyUndone`）/ 那张小票已经不在了（删过）/ 撤不干净（`.conflict`）的：不硬撤，也不再试 —— 从记号里拿掉。
    /// ⚠️ 「删过」要自己先看：回执的撤销对「要删的那一行已经不在」是照样办成（空删一下、再记一条「撤销了 …」），那样会多出一条假的回执。
    /// 别的错（存不下去）留着记号，下一趟再试。返回这一趟记的「撤销了 …」回执。
    private static func reverseRefunded(snapshot s: SubscriptionSnapshot, state: SubscriptionLedgerState,
                                        context: ModelContext) -> [ChangeRecord] {
        var posted = state.posted
        guard !posted.isEmpty else { return [] }
        var records: [ChangeRecord] = []
        for charge in s.charges where charge.refunded {
            guard let raw = posted[charge.id] else { continue }
            guard let id = UUID(uuidString: raw),
                  let record = (try? context.fetch(FetchDescriptor<ChangeRecord>(predicate: #Predicate { $0.id == id })))?.first,
                  receiptStillThere(record, context: context) else {
                posted[charge.id] = nil                 // 那条回执 / 那张小票已经不在了：没有可撤的
                continue
            }
            do {
                records.append(try HistoryEngine.undo(record, actor: .auto, context: context))
                posted[charge.id] = nil
            } catch is HistoryEngine.UndoError {
                posted[charge.id] = nil                 // 用户自己动过：不硬撤
            } catch {
                continue                                // 存不下去之类：下一趟再试
            }
        }
        if posted != state.posted { state.posted = posted }
        return records
    }

    /// 那条「自动打了 …」回执打出来的小票还在不在（它的撤销载荷里 `.deleteTransaction` 的那一行）。
    private static func receiptStillThere(_ record: ChangeRecord, context: ModelContext) -> Bool {
        let ids = (record.undoPlan?.ops ?? []).compactMap { op -> UUID? in
            if case .deleteTransaction(let id) = op { return id }
            return nil
        }
        return ids.contains { id in
            ((try? context.fetchCount(FetchDescriptor<Transaction>(predicate: #Predicate { $0.id == id }))) ?? 0) > 0
        }
    }

    /// 打一张：日期 = 扣款那天，金额 = 实际扣的；回执同 `BillsEngine` 自动打的那一种写法。
    private static func post(_ charge: SubscriptionCharge, amount: SubscriptionPrice, state: SubscriptionLedgerState,
                             context: ModelContext, now: Date, lang: String) throws -> ChangeRecord {
        let manager = TransactionManager(context: context)
        let bill = state.billID.flatMap { BillsEngine.bill(id: $0, context: context) }
        let name = bill?.merchant ?? billName(lang)
        let value = double(amount.amount)
        let category = manager.bankShopName(shopName, merchant: name)
        let receipt = try manager.insertBankRow(.init(amount: abs(value), currency: amount.currencyCode, merchant: name,
                                                      date: charge.date, category: category,
                                                      source: ReceiptSource.bill, billID: bill?.id), now: now)
        let before = bill?.lastPostedAt
        bill?.lastPostedAt = now
        let money = BankKit.money(value, receipt.currencyCode)
        let shop = BankKit.shopLabel(receipt.category)
        let day = StreetClock.calendar.component(.day, from: charge.date)
        do {
            return try BankKit.commit(kind: .postBill, actor: .auto,
                                      title: (zh: "自动打了 \(name) \(money)", en: "Auto: \(name) \(money)"),
                                      detail: (zh: "\(shop.zh) · 固定账单 · 每月 \(day) 号",
                                               en: "\(shop.en) · fixed bill · monthly on the \(BankKit.ordinal(day))"),
                                      written: [receipt], undo: [.deleteTransaction(id: receipt.id)],
                                      entityIDs: bill.map { [$0.id] } ?? [], context: context)
        } catch {
            if receipt.modelContext != nil { context.delete(receipt) }
            bill?.lastPostedAt = before
            throw error
        }
    }
}
