//
//  KeeperHeadlessSeed.swift
//  finance · v7 AI 接口批 · 第四轮 W9b：题里直接写账本的起点（对方 WIN-019 的 Q2）
//
//  `seed: {"base": "empty" | "mockup", "settings", "shops", "rules", "bills", "vault_goals", "receipts", "incomes", "ious", "claims"}`
//  —— 在底子上种几行，每行可带对方起的 `key`（结果里账本差异的行、卡上的小票、`final.keyed` 都按它带回来）。字段名见 W9-NOTES §1.2。
//
//  怎么种（任务书「照稿图夹具现成的手法、种出来要和 App 自己写出来的同形」）：
//  · 稿图夹具（`MockupBuilder`）是直接 `insert`、不走写入口的 —— 它把每一种行的口径（欠条的正负、报销留在店里、金库正存负取…）手抄了一遍。
//    这里反过来：**每一种行都调 App 自己写这种行的那个函数**（`IOUEngine.addIOU` / `settle`、`IncomeEngine.add`、`BillsEngine.add`、
//    `VaultEngine.addGoal` / `save`、`ShopsEngine.create` / `setLimit` / `close`、`RulesEngine.set`、`PowerEngine.set`、
//    `TransactionManager.insertPaidReceipt`），形状就是 App 写出来的形状，口径不用再抄一遍。
//    有日子的行（小票、进账、欠条、报销）记账时刻 = 那一天（不算补记）；没日子的（店、规则、账单、目标、存的那一笔）= 这一题的「现在」。
//  · 种的时候事件处理器一只都没装（调用方先 `StreetEvents.reset()`、种完才装）：不发章、不动告示、「刚才那笔」不指它们；
//    写入函数顺手记下的回执种完一起删掉 —— 种进去的是「本来就在账上的东西」，⛔ 撤销撤不到它们（同夹具：夹具里的旧小票也大多没有回执）。
//  · `base: "empty"` = 刚装好、走完引导的空账本：默认九家店（`TransactionManager.seedDefaultCategoriesIfEmpty`，App 第一次打开种的同一份）
//    + 设置置回默认（十分钟前第一次打开、五分钟前走完引导）。
//  种不了的（这一版）：AA 的连带（我付的 / 别人付的要成组写，题里先用一步「说一句 + 按好」写）、保修件、贴纸里的「AA」「报销」「保」
//  （小票的 `tags` 只认 tax / online）、金库的多笔流水（`saved` 只种一笔）。写了 ⇒ `bad_seed`。
//  固定账单「已经打过几张」不直接种：给 `since`（哪天加的），种完照 App 开机那样跑一遍 `BillsEngine.runDue`，到期的由 App 自己打（W9 跟进 · WIN-028）。
//  ⛔ 只在 DEBUG 构建里。
//

#if DEBUG

import Foundation
import SwiftData

@MainActor
enum KeeperHeadlessSeed {

    struct SeedError: Error, CustomStringConvertible {
        var message: String
        var description: String { message }
        init(_ message: String) { self.message = message }
    }

    static let bases: Set<String> = ["empty", "mockup"]
    static let sections: Set<String> = ["base", "settings", "shops", "rules", "bills", "vault_goals", "receipts", "incomes", "ious", "claims"]

    // MARK: - 底子

    /// 底子：没写 `seed` / 没写 `base` = 稿图夹具（含变体，同第一批）；`empty` = 刚装好的空账本（不配变体）。回底子的名字。
    /// 调用方已把全 App 的钟钉在这一题的「现在」、设置已置回稿图状态、事件处理器已清空。
    static func base(_ seed: AssistantJSON?, variants: [String], lang: String, now: Date, context: ModelContext) throws -> String {
        var name = "mockup"
        if let seed {
            guard let object = seed.objectValue else { throw SeedError("seed 要一个对象") }
            let unknown = Set(object.keys).subtracting(sections)
            guard unknown.isEmpty else { throw SeedError("seed 不认识：" + unknown.sorted().joined(separator: ", ")) }
            if let raw = seed["base"] {
                guard let text = raw.stringValue, bases.contains(text) else { throw SeedError("seed.base 只认 empty / mockup") }
                name = text
            }
        }
        if name == "empty" {
            guard variants.isEmpty else { throw SeedError("variants 只配 base: mockup") }
            let opened = freshInstallSettings(now: now)
            let pinned = StreetClock.now
            StreetClock.now = { opened }                     // 默认店是第一次打开时种的
            defer { StreetClock.now = pinned }
            try TransactionManager.seedDefaultCategoriesIfEmpty(context: context)
        } else {
            try MockupFixture.seed(into: context, lang: lang)
            for variant in variants {
                switch variant {
                case "after_keeper_entry": try MockupFixture.seedAfterKeeperEntry(context: context, lang: lang)
                case "power_on": try MockupFixture.seedPowerPlan(context: context)
                case "bill_due": try MockupFixture.makeBillDue(context: context)
                case "billing_day_20": try MockupFixture.applyBillingDay20(context: context)
                default: throw SeedError("variants 不认识：\(variant)")
                }
            }
        }
        return name
    }

    /// 刚装好、走完引导：开关全开（App 的默认）、结账日 1 号、主币种 GBP（`settings.home_currency` 可改）、
    /// 十分钟前第一次打开、五分钟前走完引导；开机那几样例行事（账单、告示、月结单）当作打开时都跑过了。回「第一次打开」那一刻。
    @discardableResult
    static func freshInstallSettings(now: Date) -> Date {
        StreetSettings.billingDay = 1
        StreetSettings.homeCurrency = MockupFixture.currency
        StreetSettings.closeReminderOn = true
        StreetSettings.boardWeeklyRefreshOn = true
        StreetSettings.soundOn = true
        StreetSettings.locationOnReceipts = true
        StreetSettings.lateEntryStamps = true
        let opened = now.addingTimeInterval(-600)
        StreetSettings.firstOpenAt = opened
        StreetSettings.onboardingCompletedAt = opened.addingTimeInterval(300)
        StreetSettings.legacyPurgedAt = opened
        StreetSettings.lastBillsRunAt = opened
        StreetSettings.lastBoardWeekKey = StreetClock.weekKey(opened)
        let lastPeriodDay = PeriodEngine.range(containing: opened).lowerBound.addingTimeInterval(-1)
        StreetSettings.lastStatementPeriodKey = PeriodEngine.key(for: lastPeriodDay)
        return opened
    }

    // MARK: - 种行

    /// 在底子上种设置与几行（顺序：设置 → 店 → 规则 → 账单 → 金库目标 → 小票 → 进账 → 欠条 → 报销 → 本期电力），回实体 id → key。
    /// 写入函数记下的回执种完删掉（见文件头）。任何一行种不进去 ⇒ 抛 `SeedError`（说清是哪一节第几行）。
    static func rows(_ seed: AssistantJSON?, now: Date, context: ModelContext) throws -> [UUID: String] {
        guard let seed else { return [:] }
        let recordsBefore = Set(((try? context.fetch(FetchDescriptor<ChangeRecord>())) ?? []).map(\.id))
        var planter = Planter(context: context, now: now)
        try planter.settings(seed["settings"])
        try planter.each(seed["shops"], "shops") { try $0.shop($1) }
        try planter.each(seed["rules"], "rules") { try $0.rule($1) }
        try planter.each(seed["bills"], "bills") { try $0.bill($1) }
        try planter.runBills()
        try planter.each(seed["vault_goals"], "vault_goals") { try $0.goal($1) }
        try planter.each(seed["receipts"], "receipts") { try $0.receipt($1) }
        try planter.each(seed["incomes"], "incomes") { try $0.income($1) }
        try planter.each(seed["ious"], "ious") { try $0.iou($1) }
        try planter.each(seed["claims"], "claims") { try $0.claim($1) }
        try planter.power()
        for record in (try? context.fetch(FetchDescriptor<ChangeRecord>())) ?? [] where !recordsBefore.contains(record.id) {
            context.delete(record)
        }
        try context.save()
        return planter.keys
    }

    @MainActor
    private struct Planter {
        let context: ModelContext
        let now: Date
        var keys: [UUID: String] = [:]
        private var usedKeys: Set<String> = []
        private var powerAmount: Double?
        /// 种过 / 动过的账单（key, 账单 id）：种完照 App 开机那样跑一遍到期的（`runBills`），再给打出来的最新一张起名 `<key>.posted`。
        private var touchedBills: [(key: String?, id: UUID)] = []

        init(context: ModelContext, now: Date) {
            self.context = context
            self.now = now
        }

        mutating func each(_ list: AssistantJSON?, _ section: String, _ body: (inout Planter, AssistantJSON) throws -> Void) throws {
            guard let list else { return }
            guard let rows = list.arrayValue else { throw SeedError("seed.\(section) 要一个数组") }
            for (i, row) in rows.enumerated() {
                do {
                    guard row.objectValue != nil else { throw SeedError("要一个对象") }
                    try body(&self, row)
                } catch let error as SeedError {
                    throw SeedError("seed.\(section)[\(i)]：\(error.message)")
                } catch {
                    throw SeedError("seed.\(section)[\(i)]：App 不肯写（\(error)）")
                }
            }
        }

        // MARK: 设置

        mutating func settings(_ json: AssistantJSON?) throws {
            guard let json else { return }
            guard let object = json.objectValue else { throw SeedError("seed.settings 要一个对象") }
            let allowed: Set<String> = ["home_currency", "billing_day", "power", "close_reminder_on", "board_weekly_refresh_on",
                                        "sound_on", "location_on_receipts", "late_entry_stamps"]
            let unknown = Set(object.keys).subtracting(allowed)
            guard unknown.isEmpty else { throw SeedError("seed.settings 不认识：" + unknown.sorted().joined(separator: ", ")) }
            if let cur = json["home_currency"]?.stringValue {
                let code = cur.trimmingCharacters(in: .whitespaces).uppercased()
                StreetSettings.homeCurrency = code
                guard StreetSettings.homeCurrency == code else { throw SeedError("seed.settings.home_currency 认不得：\(cur)") }
            }
            if let day = json["billing_day"] {
                guard let n = day.intValue, (1...28).contains(n) else { throw SeedError("seed.settings.billing_day 要 1–28") }
                StreetSettings.billingDay = n
            }
            if let power = json["power"] {
                guard let amount = power.doubleValue, amount.isFinite, amount > 0, amount < 1e12 else {
                    throw SeedError("seed.settings.power 要大于 0")
                }
                powerAmount = amount
            }
            if let v = json["close_reminder_on"]?.boolValue { StreetSettings.closeReminderOn = v }
            if let v = json["board_weekly_refresh_on"]?.boolValue { StreetSettings.boardWeeklyRefreshOn = v }
            if let v = json["sound_on"]?.boolValue { StreetSettings.soundOn = v }
            if let v = json["location_on_receipts"]?.boolValue { StreetSettings.locationOnReceipts = v }
            if let v = json["late_entry_stamps"]?.boolValue { StreetSettings.lateEntryStamps = v }
        }

        /// 本期电力（主币种、这一题「现在」所在的那一期）：别的行都种完再设（主币种、结账日可能刚改过）。
        mutating func power() throws {
            guard let amount = powerAmount else { return }
            do {
                _ = try PowerEngine.set(amount: amount, by: PowerPlan.setByMe, context: context)
            } catch {
                throw SeedError("seed.settings.power：App 不肯写（\(error)）")
            }
        }

        // MARK: 店、规则、账单、金库目标

        /// `{key, name, limit?, closed?}`：库里已有这家（默认店的中英文名、底子里的店都认）⇒ 只改额度 / 关店或重开；没有 ⇒ 开一家（图标同开店页的默认那个）。
        mutating func shop(_ row: AssistantJSON) throws {
            try only(row, ["key", "name", "limit", "closed"])
            let name = try text(row, "name")
            let limit = try optionalAmount(row, "limit")
            let shop: TransactionCategory
            if let existing = ShopNaming.resolve(name, context: context) {
                shop = existing
                if let limit, existing.monthlyLimit != limit { _ = try ShopsEngine.setLimit(existing, amount: limit, context: context) }
            } else {
                shop = try ShopsEngine.create(name: name, iconName: STIcon.newShopGrid[0], limit: limit, context: context).0
            }
            if let closed = row["closed"]?.boolValue, closed != shop.isClosed {
                _ = closed ? try ShopsEngine.close(shop, context: context) : try ShopsEngine.reopen(shop, context: context)
            }
            try remember(row, shop.id)
        }

        /// `{key, merchant, shop, user_defined?}`（默认 true = 你定的；false = 掌柜学的）。一模一样的规则已经在 ⇒ 认那一条。
        mutating func rule(_ row: AssistantJSON) throws {
            try only(row, ["key", "merchant", "shop", "user_defined"])
            let merchant = try text(row, "merchant")
            let shop = try existingShop(row)
            let userDefined = row["user_defined"]?.boolValue ?? true
            let manager = TransactionManager(context: context)
            if let same = manager.rules(sameMerchantAs: merchant).first,
               TransactionManager.categoryFoldKey(same.category) == TransactionManager.categoryFoldKey(shop.name),
               same.isUserDefined || !userDefined {
                try remember(row, same.id)
                return
            }
            let record = try RulesEngine.set(merchant: merchant, shopName: shop.name, userDefined: userDefined, moveHistory: false,
                                             context: context)
            guard let id = record.entityIDs.first else { throw SeedError("规则没写上") }
            try remember(row, id)
        }

        /// 新的一张：`{key, name, amount, currency?, day, mode: auto | ask, shop?, counts_in_power?, note?, since?, stopped?, stopped_on?}`
        /// —— `since` = 哪天加的（默认「现在」；下一张 = 那天之后的第一个 `day` 号）；`stopped_on` = 那天停掉（之前到期的照打）；`stopped: true` = 加了就停。
        /// 底子里已经有的：`{key?, name, existing: true, stopped?, since?}` —— 按名字认那一张，只停 / 再开（`since` = 哪天再开 / 停的）。
        /// 种完所有账单，照 App 开机那样跑一遍 `BillsEngine.runDue`：自动打的到期账单打出小票（记到期那天），最新一张起名 `<key>.posted`。
        mutating func bill(_ row: AssistantJSON) throws {
            if row["existing"]?.boolValue == true {
                try only(row, ["key", "name", "existing", "stopped", "since"])
                let name = try text(row, "name")
                let fold = ShopNaming.foldKey(name)
                guard let bill = BillsEngine.all(context: context).first(where: { ShopNaming.foldKey($0.merchant) == fold }) else {
                    throw SeedError("账单「\(name)」不在账上（existing 只认底子里已有的）")
                }
                let when = try row["since"].map { try date($0, "since", future: false) } ?? now
                if let stopped = row["stopped"]?.boolValue, stopped == bill.isActive {
                    _ = stopped ? try BillsEngine.stop(bill, context: context, actor: .me, now: when)
                                : try BillsEngine.resume(bill, context: context, actor: .me, now: when)
                }
                try remember(row, bill.id)
                touchedBills.append((row["key"]?.stringValue, bill.id))
                return
            }
            try only(row, ["key", "name", "amount", "currency", "day", "mode", "shop", "counts_in_power", "note", "since", "stopped",
                           "stopped_on"])
            let name = try text(row, "name")
            let amount = try requiredAmount(row, "amount")
            guard let day = row["day"]?.intValue, (1...31).contains(day) else { throw SeedError("day 要 1–31") }
            let mode = row["mode"]?.stringValue ?? "auto"
            guard mode == "auto" || mode == "ask" else { throw SeedError("mode 只认 auto / ask") }
            let shop = row["shop"] == nil ? nil : try existingShop(row).name
            let since = try row["since"].map { try date($0, "since", future: false) } ?? now
            let record = try BillsEngine.add(name: name, amount: amount, currency: currency(row), day: day, shop: shop,
                                             note: row["note"]?.stringValue, askFirst: mode == "ask",
                                             countsInPower: row["counts_in_power"]?.boolValue ?? false, income: nil,
                                             context: context, actor: .me, now: since)
            guard let id = record.entityIDs.first else { throw SeedError("账单没写上") }
            if let stopOn = try row["stopped_on"].map({ try date($0, "stopped_on", future: false) }) {
                guard stopOn >= since else { throw SeedError("stopped_on 早于 since") }
                _ = try BillsEngine.runDue(context: context, now: stopOn)          // 停之前到期的照打（同 App：每次打开都跑一遍）
                if let bill = BillsEngine.bill(id: id, context: context), bill.isActive {
                    _ = try BillsEngine.stop(bill, context: context, actor: .me, now: stopOn)
                }
            } else if row["stopped"]?.boolValue == true, let bill = BillsEngine.bill(id: id, context: context) {
                _ = try BillsEngine.stop(bill, context: context, actor: .me, now: since)
            }
            try remember(row, id)
            touchedBills.append((row["key"]?.stringValue, id))
        }

        /// 种过账单就照 App 开机那样跑一遍到期的（`BillsEngine.runDue(now:)`），给起了名字的账单最新打出来的那张起名 `<key>.posted`。
        mutating func runBills() throws {
            guard !touchedBills.isEmpty else { return }
            do {
                _ = try BillsEngine.runDue(context: context, now: now)
            } catch {
                throw SeedError("seed.bills：到期的账单打不出来（\(error)）")
            }
            for (key, id) in touchedBills {
                guard let key, let bill = BillsEngine.bill(id: id, context: context),
                      let newest = BillsEngine.postedReceipts(for: bill, context: context).first else { continue }
                try remember(key + ".posted", newest.id)
            }
        }

        /// `{key, name, target, currency?, deadline?, auto_save?, saved?, saved_date?, since?}`：`saved` = 已经存进去的一笔（key 是 `<key>.saved`；
        /// 存够了目标就标「存到了」，同 App）；`since` = 哪天开的目标（默认 `saved_date`，都没有 = 「现在」）。
        mutating func goal(_ row: AssistantJSON) throws {
            try only(row, ["key", "name", "target", "currency", "deadline", "auto_save", "saved", "saved_date", "since"])
            let name = try text(row, "name")
            let target = try requiredAmount(row, "target")
            let deadline = try row["deadline"].map { try date($0, "deadline", future: true) }
            let savedDate = try row["saved_date"].map { try date($0, "saved_date", future: false) }
            let since = try row["since"].map { try date($0, "since", future: false) } ?? savedDate ?? now
            let record = try VaultEngine.addGoal(name: name, target: target, currency: currency(row), deadline: deadline,
                                                 autoSaveAmount: try optionalAmount(row, "auto_save"),
                                                 context: context, actor: .me, now: since)
            guard let goalID = record.entityIDs.first else { throw SeedError("目标没写上") }
            try remember(row, goalID)
            if let saved = try optionalAmount(row, "saved") {
                let when = savedDate ?? since
                guard when >= since else { throw SeedError("saved_date 早于 since") }
                let deposit = try VaultEngine.save(goalID: goalID, amount: saved, context: context, actor: .me, now: when)
                if let key = row["key"]?.stringValue, let id = transaction(in: deposit, where: { $0.vaultGoalID == goalID }) {
                    try remember(key + ".saved", id)
                }
            }
        }

        // MARK: 小票、进账、欠条、报销

        /// `{key, date, merchant, amount, currency?, shop, note?, tags?: [tax, online], refund?}`。`refund: true` = 退款（负数，同 App 记的退款）。
        mutating func receipt(_ row: AssistantJSON) throws {
            try only(row, ["key", "date", "merchant", "amount", "currency", "shop", "note", "tags", "refund"])
            let day = try date(try value(row, "date"), "date", future: false)
            let shop = try existingShop(row)
            let amount = try requiredAmount(row, "amount")
            let tags = Set((row["tags"]?.arrayValue ?? []).compactMap(\.stringValue))
            let unknownTags = tags.subtracting(["tax", "online"])
            guard unknownTags.isEmpty else {
                throw SeedError("tags 这一版只认 tax / online（\(unknownTags.sorted().joined(separator: ", ")) 种不了）")
            }
            let tx = try TransactionManager(context: context).insertPaidReceipt(
                amount: row["refund"]?.boolValue == true ? -amount : amount, currency: currency(row), merchant: try text(row, "merchant"),
                date: day, category: shop.name, note: row["note"]?.stringValue, entryKind: nil, splitTag: nil,
                taxTag: tags.contains("tax") ? Transaction.taxRelevantTag : nil, isOnline: tags.contains("online"),
                location: nil, warrantyUntil: nil, source: ReceiptSource.manual, now: day)
            try remember(row, tx.id)
        }

        /// `{key, date, from, amount, currency?, source?: salary | transfer | interest | sale | other, note?}`（落库是负数，同 App 记的进账）。
        mutating func income(_ row: AssistantJSON) throws {
            try only(row, ["key", "date", "from", "amount", "currency", "source", "note"])
            let day = try date(try value(row, "date"), "date", future: false)
            let raw = row["source"]?.stringValue ?? "other"
            guard let source = IncomeSource(rawValue: raw == "other" ? "otherIncome" : raw) else {
                throw SeedError("source 只认 salary / transfer / interest / sale / other")
            }
            let record = try IncomeEngine.add(source: source, amount: try requiredAmount(row, "amount"), from: try text(row, "from"),
                                              date: day, repeatMonthly: false, currency: currency(row), note: row["note"]?.stringValue,
                                              context: context, actor: .me, now: day)
            guard let id = transaction(in: record, where: { $0.entryKind == LedgerEntryKind.income.rawValue }) else {
                throw SeedError("进账没写上")
            }
            try remember(row, id)
        }

        /// `{key, person, dir: owed_to_me | i_owe, amount, currency?, date, note?, repaid?, repaid_date?}`：
        /// 别人欠我 = 借出（正数）、我欠别人 = 借入（负数），同 App；`repaid` = 已经还了的一笔（key 是 `<key>.repaid`）。
        mutating func iou(_ row: AssistantJSON) throws {
            try only(row, ["key", "person", "dir", "amount", "currency", "date", "note", "repaid", "repaid_date"])
            let day = try date(try value(row, "date"), "date", future: false)
            let dir: IOURow.Direction
            switch row["dir"]?.stringValue {
            case "owed_to_me": dir = .owedToMe
            case "i_owe": dir = .iOwe
            default: throw SeedError("dir 只认 owed_to_me / i_owe")
            }
            let record = try IOUEngine.addIOU(dir, who: try text(row, "person"), amount: try requiredAmount(row, "amount"),
                                              currency: currency(row), date: day, note: row["note"]?.stringValue,
                                              context: context, actor: .me, now: day)
            guard let id = record.entityIDs.first else { throw SeedError("欠条没写上") }
            try remember(row, id)
            if let repaid = try optionalAmount(row, "repaid") {
                let when = try row["repaid_date"].map { try date($0, "repaid_date", future: false) } ?? min(now, day.addingTimeInterval(86_400))
                let settle = try IOUEngine.settle(id, amount: repaid, context: context, actor: .me, now: when)
                if let key = row["key"]?.stringValue,
                   let rid = transaction(in: settle, where: { $0.entryKind == LedgerEntryKind.loanRepay.rawValue }) {
                    try remember(key + ".repaid", rid)
                }
            }
        }

        /// `{key, date, merchant, amount, currency?, shop, note?, received?, received_date?}`：报销 = 店里那张贴了「报销」的小票
        /// （同 App：`reimbursable`，留在原来那家店）；`received` = 已经回款的一笔（key 是 `<key>.received`）。
        mutating func claim(_ row: AssistantJSON) throws {
            try only(row, ["key", "date", "merchant", "amount", "currency", "shop", "note", "received", "received_date"])
            let day = try date(try value(row, "date"), "date", future: false)
            let shop = try existingShop(row)
            let tx = try TransactionManager(context: context).insertPaidReceipt(
                amount: try requiredAmount(row, "amount"), currency: currency(row), merchant: try text(row, "merchant"), date: day,
                category: shop.name, note: row["note"]?.stringValue, entryKind: .reimbursable, splitTag: nil, taxTag: nil,
                isOnline: false, location: nil, warrantyUntil: nil, source: ReceiptSource.manual, now: day)
            try remember(row, tx.id)
            if let received = try optionalAmount(row, "received") {
                let when = try row["received_date"].map { try date($0, "received_date", future: false) }
                    ?? min(now, day.addingTimeInterval(86_400))
                let paid = try IOUEngine.settle(tx.id, amount: received, context: context, actor: .me, now: when)
                if let key = row["key"]?.stringValue, let rid = transaction(in: paid, where: { $0.id != tx.id }) {
                    try remember(key + ".received", rid)
                }
            }
        }

        // MARK: 小件

        private func only(_ row: AssistantJSON, _ allowed: Set<String>) throws {
            let unknown = row.keys.subtracting(allowed)
            guard unknown.isEmpty else { throw SeedError("不认识：" + unknown.sorted().joined(separator: ", ")) }
        }

        private func value(_ row: AssistantJSON, _ key: String) throws -> AssistantJSON {
            guard let v = row[key] else { throw SeedError("缺 \(key)") }
            return v
        }

        private func text(_ row: AssistantJSON, _ key: String) throws -> String {
            let t = (row[key]?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !t.isEmpty else { throw SeedError("缺 \(key)") }
            return t
        }

        private func requiredAmount(_ row: AssistantJSON, _ key: String) throws -> Double {
            guard let amount = try optionalAmount(row, key) else { throw SeedError("缺 \(key)") }
            return amount
        }

        private func optionalAmount(_ row: AssistantJSON, _ key: String) throws -> Double? {
            guard let v = row[key] else { return nil }
            guard let n = v.doubleValue, n.isFinite, n > 0, n < 1e12 else { throw SeedError("\(key) 要一个大于 0 的数") }
            return n
        }

        private func currency(_ row: AssistantJSON) -> String {
            (row["currency"]?.stringValue ?? StreetSettings.homeCurrency).trimmingCharacters(in: .whitespaces).uppercased()
        }

        /// 店要先在账上（默认九家、底子里有的、或者 `shops` 里种过的）；认不得 ⇒ 错，⛔ 不悄悄开一家。
        private func existingShop(_ row: AssistantJSON) throws -> TransactionCategory {
            let name = try text(row, "shop")
            guard let shop = ShopNaming.resolve(name, context: context) else { throw SeedError("店「\(name)」不在账上（先在 shops 里种）") }
            return shop
        }

        /// `YYYY-MM-DD`（那天中午 12 点）或 `YYYY-MM-DDTHH:MM`（本地时间）。`future: false` 的不许晚于这一题的「现在」。
        private func date(_ json: AssistantJSON, _ key: String, future: Bool) throws -> Date {
            guard let text = json.stringValue else { throw SeedError("\(key) 要日期字符串") }
            let parsed: Date?
            if text.count == 10, let day = StreetClock.date(fromDayKey: text) {
                parsed = StreetClock.calendar.date(bySettingHour: 12, minute: 0, second: 0, of: day)
            } else {
                parsed = KeeperHeadlessEval.parseTime(text)
            }
            guard let date = parsed else { throw SeedError("\(key) 读不了：\(text)") }
            if !future, date > now { throw SeedError("\(key) 晚于这一题的「现在」：\(text)") }
            return date
        }

        /// 回执里记的那几行（`entityIDs`）里，挑出满足条件的那一张小票。
        private func transaction(in record: ChangeRecord, where match: (Transaction) -> Bool) -> UUID? {
            for id in record.entityIDs {
                if let tx = ReceiptRules.transaction(id, context: context), match(tx) { return tx.id }
            }
            return nil
        }

        private mutating func remember(_ row: AssistantJSON, _ id: UUID) throws {
            guard let key = row["key"] else { return }
            guard let name = key.stringValue, !name.isEmpty else { throw SeedError("key 要一个非空字符串") }
            try remember(name, id)
        }

        private mutating func remember(_ key: String, _ id: UUID) throws {
            guard usedKeys.insert(key).inserted else { throw SeedError("key 重复：\(key)") }
            keys[id] = key
        }
    }
}

#endif
