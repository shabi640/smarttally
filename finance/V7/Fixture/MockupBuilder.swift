//
//  MockupBuilder.swift
//  finance · v7 夹具（P0-C1）
//
//  `MockupFixture.seed` 的施工队：一次 seed 一个实例。数据表与「为什么是这个数」逐组写在 docs/v7/FIXTURE.md。
//  金额全部用整数便士（JPY 用整数日元）算，落库才换 Double。
//

import Foundation
import SwiftData

final class MockupBuilder {

    let context: ModelContext
    let zh: Bool

    /// 每一天（dayKey）的店里小票（entryKind == nil、GBP），给日结单、章用。
    private var shopReceiptsByDay: [String: [Transaction]] = [:]
    /// 小票 id → 发给它的章（回执的 awardIDs / 撤销载荷用）。
    private var awardsByReceipt: [UUID: [UUID]] = [:]
    /// 11 月每一天的日结单。
    private var dayCloses: [String: DayClose] = [:]
    /// 名字 → 那一行（默认店按规范名，自己开的店按当前语言的名字）。
    private var shops: [String: TransactionCategory] = [:]
    /// 宠物铺的 3 张（回执「合并 宠物铺 → 日用铺」的载荷用）。
    private var petsReceiptIDs: [UUID] = []
    private var autoSaveNovID: UUID?

    init(context: ModelContext, zh: Bool) {
        self.context = context
        self.zh = zh
    }

    func t(_ zh: String, _ en: String) -> String { self.zh ? zh : en }
    var gymName: String { t("健身", "Gym") }
    var petsName: String { t("宠物", "Pets") }
    let gbp = MockupFixture.currency

    private func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12, _ min: Int = 0) -> Date {
        MockupFixture.date(y, m, d, h, min)
    }

    // MARK: - 总装

    func build() {
        buildShops()
        buildRules()
        buildTemplates()
        buildGoals()
        buildNovember()
        buildOctober()
        buildSeptember()
        buildAugust()
        buildEarlierMonths()
        buildBank()
        buildYen()
        buildDayClosesAndSeals()
        buildStamps()
        buildStatements()
        buildPowerPlans()
        buildBulletin()
        buildItems()
        buildWarranties()
        buildHistory()
    }

    // MARK: - 小票

    @discardableResult
    private func receipt(_ date: Date, _ shop: String, _ merchant: String, pence: Int,
                         note: String? = nil, kind: LedgerEntryKind? = nil,
                         source: String = ReceiptSource.manual, created: Date? = nil, id: UUID? = nil,
                         online: Bool = false, tax: Bool = false, shared: Bool = false,
                         currency: String? = nil, minorUnits: Int = 100,
                         lat: Double? = nil, lon: Double? = nil, place: String? = nil,
                         settledAt: Date? = nil, splitSourceID: UUID? = nil, vaultGoalID: UUID? = nil,
                         taxNote: String? = nil) -> Transaction {
        let tx = Transaction(amount: Double(pence) / Double(minorUnits),
                             currencyCode: currency ?? gbp,
                             merchant: merchant, date: date, category: shop,
                             latitude: lat, longitude: lon, locationName: place,
                             cardName: online ? nil : "Visa 4821",
                             createdAt: created ?? date,
                             note: note, entryKind: kind?.rawValue, settledAt: settledAt,
                             splitTag: shared ? Transaction.sharedSplitTag : nil,
                             taxTag: tax ? Transaction.taxRelevantTag : nil,
                             splitSourceID: splitSourceID,
                             isOnline: online, vaultGoalID: vaultGoalID, source: source)
        if let id { tx.id = id }
        tx.taxNote = taxNote   // R3：报税备注单独一格（64 REASON / 65 行小字 / 鞋盒 CSV 读它）
        context.insert(tx)
        if kind == nil {
            // GBP 和 JPY 的店小票都进当天的名单：章的配额按天给（11 / 12 个），先挂到当天的小票上、剩下的才是匿名填充 ——
            // 日元街 10.07 的 6 张这样各得一个章（25 屏「6 个章」），总数 1,318 不变（总控 2026-11-09 补；原来只收 GBP，日元街是 0 个章）
            shopReceiptsByDay[StreetClock.dayKey(date), default: []].append(tx)
        }
        return tx
    }

    /// 一行便于写表的规格。
    private struct Row {
        let d: Int, h: Int, m: Int
        let shop: String
        let merchant: String
        let pence: Int
        let note: String?
        init(_ d: Int, _ h: Int, _ m: Int, _ shop: String, _ merchant: String, _ pence: Int, _ note: String? = nil) {
            self.d = d; self.h = h; self.m = m; self.shop = shop; self.merchant = merchant; self.pence = pence; self.note = note
        }
    }

    private func zhNote(_ key: String?) -> String? {
        guard let key else { return nil }
        let table: [String: String] = ["和朋友": "with friends", "和同事": "with colleagues", "公交": "bus",
                                       "地铁": "tube", "晚饭": "dinner", "午饭": "lunch",
                                       "早上的拿铁": "morning latte", "牛奶和水果": "milk and fruit",
                                       "和客户吃饭": "client dinner", "软件": "software", "出差": "work trip",
                                       "去曼城见客户": "client visit · Manchester", "键盘": "keyboard",
                                       "电影": "cinema", "保龄球": "bowling"]
        return zh ? key : (table[key] ?? key)
    }

    private func zhMerchant(_ name: String) -> String {
        let table: [String: String] = ["星巴克": "Starbucks", "楼下面馆": "Noodle bar", "房租": "Rent"]
        return zh ? name : (table[name] ?? name)
    }

    /// `count` 张、合计 `totalPence`，日期均匀撒在 `days` 里，商家轮流取，最后一张吃掉零头。
    @discardableResult
    private func spread(_ y: Int, _ m: Int, days: ClosedRange<Int>, shop: String, merchants: [String],
                        count: Int, totalPence: Int, notes: [String?] = [nil], hour: Int = 12,
                        seed: Int, tax: Bool = false, late: Set<Int> = []) -> [Transaction] {
        guard count > 0 else { return [] }
        let weights = (0..<count).map { (i: Int) -> Int in 10 + ((i * 7 + seed * 3) % 9) }
        let weightSum = weights.reduce(0, +)
        var amounts = weights.map { (w: Int) -> Int in totalPence * w / weightSum }
        amounts[count - 1] += totalPence - amounts.reduce(0, +)
        var out: [Transaction] = []
        for i in 0..<count {
            let day = days.lowerBound + (i * days.count) / count
            let when = at(y, m, day, hour + (i % 3) * 2, (i * 13 + seed) % 60)
            let created = late.contains(i) ? at(y, m, day + 1, 9, 30) : when
            let name = merchants[i % merchants.count]
            out.append(receipt(when, shop, zhMerchant(name), pence: amounts[i],
                               note: zhNote(notes[i % notes.count]), created: created, tax: tax))
        }
        return out
    }

    // MARK: - 店

    private func buildShops() {
        // 街上的顺序照 01 / 29 屏：咖啡 · 日用 · 出行 · 吃饭 · 买买 · 玩乐 · 健身 · 房子 · 订阅（其他排最后）。
        let order = ["coffee", "daily", "go", "eat", "buy", "play", "gym", "home", "sub", "other"]
        for (index, key) in order.enumerated() {
            if key == "gym" {
                let gym = TransactionCategory(name: gymName, iconName: "gym", sortOrder: index,
                                              isUserCreated: true, createdAt: at(2026, 9, 5, 19, 0))
                context.insert(gym)
                shops[gymName] = gym
                continue
            }
            guard let shop = DefaultShops.shop(systemKey: key) else { continue }
            let row = TransactionCategory(name: shop.canonicalName, systemKey: shop.systemKey,
                                          iconName: shop.iconName, sortOrder: index,
                                          createdAt: MockupFixture.firstOpenAt)
            // 按店额度：咖啡 £120（13 / 41）、买买 £150（02 / 16）。
            if key == "coffee" { row.monthlyLimit = 120 }
            if key == "buy" { row.monthlyLimit = 150 }
            context.insert(row)
            shops[shop.canonicalName] = row
        }
        // 关掉的店（29 屏「宠物 · 9 月关的 · 3 张小票还在」）。
        let pets = TransactionCategory(name: petsName, iconName: "dog", sortOrder: order.count,
                                       isClosed: true, closedAt: at(2026, 9, 28, 20, 0),
                                       isUserCreated: true, createdAt: at(2026, 8, 5, 18, 0))
        context.insert(pets)
        shops[petsName] = pets
    }

    // MARK: - 掌柜的规则（57 屏：23 条 · 掌柜学的 17 · 你定的 6）

    private func buildRules() {
        struct R { let merchant: String; let shop: String; let mine: Bool; let hits: Int; let m: Int; let d: Int }
        let rows: [R] = [
            R(merchant: zhMerchant("星巴克"), shop: "Coffee", mine: false, hits: 41, m: 8, d: 3),
            R(merchant: "Costa", shop: "Coffee", mine: false, hits: 6, m: 9, d: 12),
            R(merchant: "Pret", shop: "Coffee", mine: true, hits: 9, m: 8, d: 15),
            R(merchant: "Nando's", shop: "Food", mine: false, hits: 18, m: 8, d: 9),
            R(merchant: "Wagamama", shop: "Food", mine: false, hits: 4, m: 8, d: 22),
            R(merchant: zhMerchant("楼下面馆"), shop: "Food", mine: true, hits: 11, m: 8, d: 5),
            R(merchant: "Tesco", shop: "Grocery", mine: false, hits: 23, m: 8, d: 2),
            R(merchant: "Sainsbury's", shop: "Grocery", mine: false, hits: 7, m: 8, d: 11),
            R(merchant: "M&S", shop: "Grocery", mine: false, hits: 5, m: 8, d: 19),
            R(merchant: "Boots", shop: "Grocery", mine: true, hits: 3, m: 9, d: 2),
            R(merchant: "TfL", shop: "Travel", mine: false, hits: 52, m: 8, d: 1),
            R(merchant: "Uber", shop: "Travel", mine: false, hits: 6, m: 8, d: 16),
            R(merchant: "Trainline", shop: "Travel", mine: false, hits: 3, m: 9, d: 9),
            R(merchant: "Lime", shop: "Travel", mine: true, hits: 2, m: 10, d: 4),
            R(merchant: "Amazon", shop: "Shopping", mine: false, hits: 9, m: 8, d: 7),
            R(merchant: "Zara", shop: "Shopping", mine: false, hits: 4, m: 9, d: 21),
            R(merchant: "Apple", shop: "Shopping", mine: true, hits: 2, m: 10, d: 2),
            R(merchant: zhMerchant("房租"), shop: "Home", mine: false, hits: 4, m: 8, d: 6),
            R(merchant: t("电费", "Electricity"), shop: "Home", mine: false, hits: 3, m: 8, d: 24),   // 原型写的是某家电力公司的名字，用户 11-09 说真公司名不能当设计
            R(merchant: "IKEA", shop: "Home", mine: true, hits: 1, m: 9, d: 13),
            R(merchant: "Netflix", shop: "Subs", mine: false, hits: 4, m: 8, d: 6),
            R(merchant: "Spotify", shop: "Subs", mine: false, hits: 2, m: 8, d: 1),
            R(merchant: "Adobe", shop: "Subs", mine: false, hits: 3, m: 8, d: 12),
        ]
        for r in rows {
            context.insert(CategoryRule(merchantKeyword: r.merchant, category: r.shop,
                                        isUserDefined: r.mine, createdAt: at(2026, r.m, r.d, 20, 0),
                                        hitCount: r.hits))
        }
    }

    // MARK: - 固定账单 / 自动进账（27 / 28 / 49 / 50 / 42）

    private func buildTemplates() {
        let rent = RecurringTemplate(merchant: zhMerchant("房租"), amount: 1200, currency: gbp, categoryName: "Home",
                                     period: RecurringTemplate.periodMonthly, nextDueDate: at(2026, 12, 6, 6, 0),
                                     isActive: true, anchorDay: 6, askFirst: false,
                                     lastPostedAt: at(2026, 11, 6, 6, 0), note: t("房东 · 自动缴", "landlord · auto pay"))
        rent.id = MockupFixture.IDs.billRent
        let netflix = RecurringTemplate(merchant: "Netflix", amount: 15.99, currency: gbp, categoryName: "Subs",
                                        period: RecurringTemplate.periodMonthly, nextDueDate: at(2026, 12, 6, 6, 5),
                                        isActive: true, anchorDay: 6, lastPostedAt: at(2026, 11, 6, 6, 5))
        netflix.id = MockupFixture.IDs.billNetflix
        // 先问我的电费：基础状态 = 27 屏「下一张 12.24」（11 月这期已跳过）；49 / 50 屏走 `MockupFixture.makeBillDue`。
        // 账单就叫「电费 / Electricity」（原型写的是某家电力公司的名字，用户 2026-11-09 说真公司名不能当设计；稿图 16 那行本来也写「电费 62」），
        // 备注留空 —— 不然 50 的标题会印成「电费 · 电费」。
        let power = RecurringTemplate(merchant: t("电费", "Electricity"), amount: 62, currency: gbp, categoryName: "Home",
                                      period: RecurringTemplate.periodMonthly, nextDueDate: at(2026, 12, 24, 9, 0),
                                      isActive: true, anchorDay: 24, askFirst: true, lastPostedAt: at(2026, 7, 24, 9, 0),
                                      skippedPeriodKey: MockupFixture.periodKey(2026, 11), note: nil)
        power.id = MockupFixture.IDs.billElectricity
        // 停掉的 Spotify（27 屏「10.01 停的 · 之前打过 2 张 · 10.99」）。
        let spotify = RecurringTemplate(merchant: "Spotify", amount: 10.99, currency: gbp, categoryName: "Subs",
                                        period: RecurringTemplate.periodMonthly, nextDueDate: at(2026, 10, 1, 7, 0),
                                        isActive: false, anchorDay: 1, lastPostedAt: at(2026, 9, 1, 7, 0))
        spotify.id = MockupFixture.IDs.billSpotify
        // 工资 20 号自动进（进账模板：entryKind income、金额为负 = 钱进来）。
        let salary = RecurringTemplate(merchant: t("公司", "Work"), amount: -3200, currency: gbp,
                                       categoryName: IncomeSource.salary.rawValue,
                                       period: RecurringTemplate.periodMonthly, nextDueDate: at(2026, 12, 20, 8, 0),
                                       isActive: true, anchorDay: 20, entryKind: LedgerEntryKind.income.rawValue,
                                       lastPostedAt: at(2026, 11, 20, 8, 0))
        salary.id = MockupFixture.IDs.incomeSalaryTemplate
        for tpl in [rent, netflix, power, spotify, salary] { context.insert(tpl) }
    }

    // MARK: - 金库目标（43）

    private func buildGoals() {
        context.insert(VaultGoal(id: MockupFixture.IDs.goalJapan, name: t("日本机票", "Japan flights"),
                                 target: 1200, currencyCode: gbp, deadline: at(2026, 12, 15, 23, 59),
                                 autoSaveAmount: 300, sortOrder: 0, createdAt: at(2026, 9, 30, 20, 0)))
        context.insert(VaultGoal(id: MockupFixture.IDs.goalEmergency, name: t("应急", "Emergency"),
                                 target: 3000, currencyCode: gbp, deadline: nil, autoSaveAmount: nil,
                                 sortOrder: 1, createdAt: at(2026, 8, 20, 20, 0)))
    }

    // MARK: - 11 月（本月）

    private func buildNovember() {
        let I = MockupFixture.IDs.self
        // 今天（01 / 26 / 69 / 70）：三张 £49.50，带位置（26 屏的路线：3.1 km）。
        receipt(at(2026, 11, 24, 8, 12), "Coffee", zhMerchant("星巴克"), pence: 460, note: zhNote("早上的拿铁"),
                id: I.todayStarbucks, lat: 51.5137, lon: -0.1337, place: t("星巴克 · Soho", "Starbucks · Soho"))
        receipt(at(2026, 11, 24, 12, 40), "Grocery", "Tesco", pence: 3820, note: zhNote("牛奶和水果"),
                id: I.todayTesco, lat: 51.5170, lon: -0.1500, place: "Tesco")
        receipt(at(2026, 11, 24, 13, 30), "Travel", "TfL", pence: 670, note: zhNote("地铁"),
                id: I.todayTfL, lat: 51.5152, lon: -0.1418, place: t("Oxford Circus 站", "Oxford Circus station"))
        // 昨天 11.23（01）：三张 £48.50，Nando's 是今天 09:12 补记的（14），Amazon 线上，Zara 退款。
        receipt(at(2026, 11, 23, 12, 30), "Food", "Nando's", pence: 2450, note: zhNote("和同事"),
                source: ReceiptSource.keeper, created: at(2026, 11, 24, 9, 12), id: I.yesterdayNandos,
                tax: true, lat: 51.5131, lon: -0.1355, place: "Nando's · Soho",
                taxNote: zhNote("和客户吃饭"))   // 14 TAGS「税 和客户吃饭」/ 64 REASON / 65 第一行：报税备注，不是小票备注（R3）
        receipt(at(2026, 11, 23, 20, 15), "Shopping", "Amazon", pence: 5900, id: I.yesterdayAmazon, online: true)
        receipt(at(2026, 11, 23, 21, 2), "Shopping", "Zara", pence: -3500, id: I.yesterdayZara)
        // 11.22 AA（18 / 19 / 20）：一共 £96，我的那份 £24 记进吃饭铺（共享标），三份欠条在 buildBank。
        receipt(at(2026, 11, 22, 19, 40), "Food", "Nando's", pence: 2400,
                note: t("和同事 · 阿明 小周 Sam", "with colleagues · Ming Zhou Sam"),
                source: ReceiptSource.keeper, id: I.aaMine, shared: true)
        // 6 号的两张固定账单（自动打，source bill）。
        receipt(at(2026, 11, 6, 6, 0), "Home", zhMerchant("房租"), pence: 120000, source: ReceiptSource.bill)
        receipt(at(2026, 11, 6, 6, 5), "Subs", "Netflix", pence: 1599, source: ReceiptSource.bill, online: true)
        // 其余 42 张：日合计逐日对上 10 屏的格子（6 号 = £1,245.79），按店合计与次数对上 01 屏的街。
        let rows: [Row] = [
            Row(1, 12, 30, "Food", "Nando's", 5020, "和朋友"), Row(1, 18, 40, "Travel", "TfL", 180, "公交"),
            Row(2, 8, 20, "Coffee", "星巴克", 530), Row(2, 20, 30, "Food", "Deliveroo", 2570),
            Row(3, 8, 40, "Travel", "TfL", 560, "地铁"), Row(3, 18, 30, "Grocery", "Sainsbury's", 1240),
            Row(4, 8, 15, "Coffee", "星巴克", 460), Row(4, 19, 40, "Food", "Wagamama", 5940, "和朋友"),
            Row(5, 8, 40, "Travel", "TfL", 180, "公交"), Row(5, 12, 35, "Food", "Pret", 2520, "和同事"),
            Row(6, 8, 10, "Coffee", "Pret", 480), Row(6, 19, 30, "Grocery", "Tesco", 2500),
            Row(7, 11, 20, "Travel", "TfL", 640, "地铁"), Row(7, 11, 50, "Grocery", "Tesco", 3160),
            Row(8, 13, 0, "Food", "Nando's", 4230, "和同事"), Row(8, 16, 30, "Travel", "TfL", 270, "公交"),
            Row(10, 8, 5, "Coffee", "Costa", 390), Row(10, 23, 10, "Travel", "Uber", 1810),
            Row(11, 18, 40, "Shopping", "Uniqlo", 5900),
            Row(12, 8, 40, "Travel", "TfL", 180, "公交"), Row(12, 19, 0, "Food", "楼下面馆", 3420, "晚饭"),
            Row(13, 8, 20, "Coffee", "星巴克", 420), Row(13, 18, 10, "Grocery", "Sainsbury's", 3680),
            Row(14, 10, 30, "Travel", "TfL", 450, "地铁"), Row(14, 20, 0, "Food", "Deliveroo", 2350),
            Row(15, 12, 0, "Grocery", "Tesco", 2580), Row(15, 15, 20, "Travel", "TfL", 720, "地铁"),
            Row(16, 8, 40, "Travel", "TfL", 180, "公交"), Row(16, 12, 30, "Food", "Pret", 1720, "午饭"),
            Row(17, 18, 50, "Shopping", "Muji", 5500), Row(17, 23, 30, "Travel", "Uber", 1700),
            Row(18, 8, 10, "Coffee", "星巴克", 460, "和朋友"), Row(18, 12, 40, "Food", "Pret", 1940, "和同事"),
            Row(19, 8, 40, "Travel", "TfL", 720, "地铁"), Row(19, 18, 40, "Grocery", "M&S", 3080),
            Row(20, 8, 40, "Travel", "TfL", 360, "公交"), Row(20, 19, 10, "Food", "楼下面馆", 4240, "晚饭"),
            Row(21, 10, 20, "Coffee", "星巴克", 460), Row(21, 16, 0, "Grocery", "Boots", 2540),
            Row(22, 10, 15, "Coffee", "Pret", 520), Row(22, 18, 55, "Travel", "TfL", 180, "公交"),
        ]
        for r in rows {
            receipt(at(2026, 11, r.d, r.h, r.m), r.shop, zhMerchant(r.merchant), pence: r.pence,
                    note: zhNote(r.note), online: r.merchant == "Deliveroo")
        }
    }

    // MARK: - 10 月（上月：11 屏月结单 + 「上月同期」）

    private func buildOctober() {
        // 1–23 号（上月同期 = 10.01–10.24 09:41 前；24 号整天不放小票，免得口径边界两可）：合计 £2,011.79。
        // 吃饭 23 张 £402（12 屏「上月同期 £402」）· 咖啡 14 张 £68（13 屏「上月同期 £68」）。
        spread(2026, 10, days: 1...23, shop: "Food",
               merchants: ["Nando's", "Pret", "楼下面馆", "Nando's", "Deliveroo", "Pret", "Wagamama", "Nando's"],
               count: 23, totalPence: 40200, notes: ["和同事", nil, "晚饭", "和朋友", nil, "午饭"],
               hour: 12, seed: 1, late: [4, 11, 17])
        spread(2026, 10, days: 1...23, shop: "Coffee",
               merchants: ["星巴克", "星巴克", "Pret", "星巴克", "星巴克", "Costa", "星巴克",
                           "星巴克", "Pret", "星巴克", "星巴克", "星巴克", "星巴克", "星巴克"],
               count: 14, totalPence: 6800, hour: 8, seed: 2)
        spread(2026, 10, days: 1...23, shop: "Grocery",
               merchants: ["Tesco", "Sainsbury's", "M&S", "Tesco", "Boots"], count: 9, totalPence: 16500,
               hour: 18, seed: 3)
        spread(2026, 10, days: 1...23, shop: "Travel", merchants: ["TfL"], count: 12, totalPence: 6600,
               notes: ["地铁"], hour: 8, seed: 4)
        receipt(at(2026, 10, 14, 21, 0), "Shopping", "Amazon", pence: 5900, online: true)   // 11 屏「最大一张 Amazon £59 · 10.14」
        receipt(at(2026, 10, 8, 18, 30), "Shopping", "Muji", pence: 879)
        receipt(at(2026, 10, 11, 20, 0), "Fun", "Odeon", pence: 1500, note: zhNote("电影"))
        receipt(at(2026, 10, 6, 6, 0), "Home", zhMerchant("房租"), pence: 120000, source: ReceiptSource.bill)
        receipt(at(2026, 10, 6, 6, 5), "Subs", "Netflix", pence: 2800, source: ReceiptSource.bill, online: true)
        // 25–31 号：吃饭净 −£14（含一张 Deliveroo 退款）· 咖啡 £28 · 日用 £61 · 出行 £22 · 买买 £11.21 · 玩乐 £20。
        spread(2026, 10, days: 25...31, shop: "Food", merchants: ["Pret", "楼下面馆", "Nando's", "Pret"],
               count: 4, totalPence: 1600, notes: ["午饭"], hour: 12, seed: 5)
        receipt(at(2026, 10, 29, 20, 10), "Food", "Deliveroo", pence: -3000)
        spread(2026, 10, days: 25...31, shop: "Coffee", merchants: ["星巴克", "星巴克", "Pret", "星巴克", "星巴克"],
               count: 5, totalPence: 2800, hour: 8, seed: 6)
        spread(2026, 10, days: 25...31, shop: "Grocery", merchants: ["Tesco", "Sainsbury's", "Tesco"],
               count: 3, totalPence: 6100, hour: 18, seed: 7)
        spread(2026, 10, days: 25...31, shop: "Travel", merchants: ["TfL"], count: 4, totalPence: 2200,
               notes: ["地铁"], hour: 9, seed: 8)
        receipt(at(2026, 10, 27, 17, 0), "Shopping", "Flying Tiger", pence: 450)
        receipt(at(2026, 10, 30, 17, 30), "Shopping", "Muji", pence: 671)
        receipt(at(2026, 10, 30, 20, 0), "Fun", "Odeon", pence: 900, note: zhNote("电影"))
        receipt(at(2026, 10, 31, 20, 0), "Fun", "All Star Lanes", pence: 1100, note: zhNote("保龄球"))
    }

    // MARK: - 9 月（£2,490 · 79 张：吃饭 £508 —— 11 屏「比 9 月 −£120」；健身 2 张 £60；宠物 1 张）

    private func buildSeptember() {
        spread(2026, 9, days: 1...30, shop: "Food",
               merchants: ["Nando's", "Pret", "楼下面馆", "Deliveroo", "Wagamama", "Pret"],
               count: 24, totalPence: 50800, notes: ["和同事", "午饭", "晚饭", nil], hour: 12, seed: 11)
        spread(2026, 9, days: 1...30, shop: "Coffee", merchants: ["星巴克", "星巴克", "Pret", "Costa", "星巴克"],
               count: 19, totalPence: 9140, hour: 8, seed: 12)
        spread(2026, 9, days: 1...30, shop: "Grocery", merchants: ["Tesco", "Sainsbury's", "Robert Dyas", "M&S"],
               count: 13, totalPence: 25160, hour: 18, seed: 13)
        spread(2026, 9, days: 1...30, shop: "Travel", merchants: ["TfL", "Uber"], count: 12, totalPence: 11200,
               hour: 9, seed: 14)
        spread(2026, 9, days: 2...28, shop: "Shopping", merchants: ["Argos", "Amazon", "Zara"], count: 5,
               totalPence: 20700, hour: 19, seed: 15)
        receipt(at(2026, 9, 8, 19, 0), gymName, "PureGym", pence: 3000)
        receipt(at(2026, 9, 22, 19, 0), gymName, "PureGym", pence: 3000)
        petsReceiptIDs.append(receipt(at(2026, 9, 14, 11, 0), petsName, "Pets at Home", pence: 3200).id)
        receipt(at(2026, 9, 6, 6, 0), "Home", zhMerchant("房租"), pence: 120000, source: ReceiptSource.bill)
        receipt(at(2026, 9, 6, 6, 5), "Subs", "Netflix", pence: 1701, source: ReceiptSource.bill, online: true)
        receipt(at(2026, 9, 1, 7, 0), "Subs", "Spotify", pence: 1099, source: ReceiptSource.bill, online: true)
    }

    // MARK: - 8 月（£1,870：电力剩 £558 = 1,200 −（1,870 − 固定 1,228））

    private func buildAugust() {
        spread(2026, 8, days: 1...31, shop: "Food", merchants: ["Nando's", "Pret", "楼下面馆", "Wagamama"],
               count: 14, totalPence: 26000, notes: ["和同事", "午饭", "晚饭"], hour: 12, seed: 21)
        spread(2026, 8, days: 1...31, shop: "Coffee", merchants: ["星巴克", "Pret", "星巴克", "Costa"],
               count: 15, totalPence: 7000, hour: 8, seed: 22)
        spread(2026, 8, days: 1...31, shop: "Grocery", merchants: ["Tesco", "Sainsbury's", "M&S"],
               count: 9, totalPence: 16800, hour: 18, seed: 23)
        spread(2026, 8, days: 1...31, shop: "Travel", merchants: ["TfL"], count: 11, totalPence: 6400,
               notes: ["地铁"], hour: 9, seed: 24)
        receipt(at(2026, 8, 18, 19, 0), "Shopping", "Uniqlo", pence: 3000)
        petsReceiptIDs.append(receipt(at(2026, 8, 10, 11, 0), petsName, "Pets at Home", pence: 2400).id)
        petsReceiptIDs.append(receipt(at(2026, 8, 24, 11, 0), petsName, "Pets at Home", pence: 2600).id)
        receipt(at(2026, 8, 6, 6, 0), "Home", zhMerchant("房租"), pence: 120000, source: ReceiptSource.bill)
        receipt(at(2026, 8, 6, 6, 5), "Subs", "Netflix", pence: 1701, source: ReceiptSource.bill, online: true)
        receipt(at(2026, 8, 1, 7, 0), "Subs", "Spotify", pence: 1099, source: ReceiptSource.bill, online: true)
    }

    // MARK: - 2025-12 … 2026-07（51 屏「近 12 个月」的柱；4 月 6 日起的税票进 65 屏鞋盒）

    private func buildEarlierMonths() {
        // (年, 月, 当月合计便士)：51 屏 MONTHS。
        let months: [(Int, Int, Int)] = [(2025, 12, 238000), (2026, 1, 212000), (2026, 2, 198000),
                                         (2026, 3, 226000), (2026, 4, 231000), (2026, 5, 209000),
                                         (2026, 6, 244000), (2026, 7, 218000)]
        // 税票（2026/27 税年 4.6 起，连同 11 月两张 = 23 张 £1,842：吃饭 612 · 出行 488 · 买买 420 · 订阅 322）。
        struct Tax { let m: Int; let d: Int; let shop: String; let merchant: String; let pence: Int; let note: String }
        let taxes: [Tax] = [
            Tax(m: 4, d: 10, shop: "Food", merchant: "Dishoom", pence: 9800, note: "和客户吃饭"),
            Tax(m: 4, d: 23, shop: "Food", merchant: "Hawksmoor", pence: 10450, note: "和客户吃饭"),
            Tax(m: 4, d: 15, shop: "Travel", merchant: "Trainline", pence: 8600, note: "去曼城见客户"),
            Tax(m: 4, d: 18, shop: "Shopping", merchant: "Apple", pence: 12900, note: "键盘"),
            Tax(m: 4, d: 12, shop: "Subs", merchant: "Adobe", pence: 5299, note: "软件"),
            Tax(m: 4, d: 28, shop: "Subs", merchant: "Adobe", pence: 5705, note: "软件"),
            Tax(m: 5, d: 14, shop: "Food", merchant: "Dishoom", pence: 9200, note: "和客户吃饭"),
            Tax(m: 5, d: 7, shop: "Travel", merchant: "Trainline", pence: 9400, note: "去曼城见客户"),
            Tax(m: 5, d: 21, shop: "Travel", merchant: "Trainline", pence: 8850, note: "出差"),
            Tax(m: 5, d: 19, shop: "Shopping", merchant: "Currys", pence: 9600, note: "键盘"),
            Tax(m: 5, d: 12, shop: "Subs", merchant: "Adobe", pence: 5299, note: "软件"),
            Tax(m: 6, d: 9, shop: "Food", merchant: "Hawksmoor", pence: 9900, note: "和客户吃饭"),
            Tax(m: 6, d: 25, shop: "Food", merchant: "Dishoom", pence: 9600, note: "和客户吃饭"),
            Tax(m: 6, d: 16, shop: "Travel", merchant: "Trainline", pence: 9250, note: "出差"),
            Tax(m: 6, d: 20, shop: "Shopping", merchant: "Apple", pence: 10500, note: "键盘"),
            Tax(m: 6, d: 12, shop: "Subs", merchant: "Adobe", pence: 5299, note: "软件"),
            Tax(m: 6, d: 26, shop: "Subs", merchant: "Adobe", pence: 5299, note: "软件"),
            Tax(m: 7, d: 15, shop: "Food", merchant: "Dishoom", pence: 9800, note: "和客户吃饭"),
            Tax(m: 7, d: 9, shop: "Travel", merchant: "Trainline", pence: 8900, note: "出差"),
            Tax(m: 7, d: 22, shop: "Shopping", merchant: "Currys", pence: 9000, note: "键盘"),
            Tax(m: 7, d: 12, shop: "Subs", merchant: "Adobe", pence: 5299, note: "软件"),
        ]
        for (y, m, total) in months {
            // 固定：房租 £1,200（6 号）+ Netflix £15.99（6 号）。这几个月在开街（08.01）之前，记作手记导入的。
            receipt(at(y, m, 6, 6, 0), "Home", zhMerchant("房租"), pence: 120000)
            receipt(at(y, m, 6, 6, 5), "Subs", "Netflix", pence: 1599, online: true)
            var variable = total - 121599
            // 电费（先问我）往月打过的三张：7 月 £62（上回）· 6 月 £58 · 5 月 £71 ⇒ 50 屏芯片「£62 · 上回 / £58 / £71 / 平均 £64」。
            // 稿图把 58 / 71 标在 10 / 9 月，但 10 月月结单的「房子 · 订阅 1,228」容不下一张电费，所以放在月结单只记总数的往月，
            // 从当月的浮动开销里扣掉，月总数不变（总控 2026-11-09）。
            if y == 2026, let p = [5: 7100, 6: 5800, 7: 6200][m] {
                receipt(at(y, m, 24, 9, 0), "Home", t("电费", "Electricity"), pence: p, source: ReceiptSource.bill)
                variable -= p
            }
            for tax in taxes where y == 2026 && tax.m == m {
                // 鞋盒那几张：那句话既是小票备注也是报税备注（65 的行小字 / 66 的「报税备注」列读 taxNote —— R3）
                receipt(at(y, m, tax.d, 19, 30), tax.shop, tax.merchant, pence: tax.pence, note: zhNote(tax.note),
                        online: tax.shop == "Subs", tax: true, taxNote: zhNote(tax.note))
                variable -= tax.pence
            }
            // 其余按店分：吃饭 40% · 日用 25% · 出行 9% · 咖啡 6% · 买买 12% · 玩乐吃零头。
            let food = variable * 40 / 100, grocery = variable * 25 / 100, travel = variable * 9 / 100
            let coffee = variable * 6 / 100, shopping = variable * 12 / 100
            let fun = variable - food - grocery - travel - coffee - shopping
            let last = StreetClock.calendar.range(of: .day, in: .month, for: at(y, m, 1))?.count ?? 28
            let seed = y * 12 + m
            spread(y, m, days: 1...last, shop: "Food", merchants: ["Nando's", "Pret", "楼下面馆", "Deliveroo"],
                   count: 5, totalPence: food, notes: ["和朋友", "午饭", "晚饭"], hour: 12, seed: seed)
            spread(y, m, days: 1...last, shop: "Grocery", merchants: ["Tesco", "Sainsbury's"], count: 4,
                   totalPence: grocery, hour: 18, seed: seed + 1)
            spread(y, m, days: 1...last, shop: "Travel", merchants: ["TfL"], count: 5, totalPence: travel,
                   notes: ["地铁"], hour: 8, seed: seed + 2)
            spread(y, m, days: 1...last, shop: "Coffee", merchants: ["星巴克", "Pret"], count: 6,
                   totalPence: coffee, hour: 8, seed: seed + 3)
            spread(y, m, days: 2...last, shop: "Shopping", merchants: ["Uniqlo"], count: 1,
                   totalPence: shopping, hour: 19, seed: seed + 4)
            spread(y, m, days: 3...last, shop: "Fun", merchants: ["Odeon"], count: 1, totalPence: fun,
                   notes: ["电影"], hour: 20, seed: seed + 5)
        }
    }

    // MARK: - 钱庄：进账 · 借还 · 金库（20 / 37 / 42 / 43 / 48）

    private func buildBank() {
        let I = MockupFixture.IDs.self
        let bank = DefaultShops.bankCategoryName
        // 进账（金额为负 = 钱进来；category = IncomeSource 键，merchant = 谁给的）。
        for (m, id) in [(8, nil), (9, nil), (10, I.incomeSalaryOct), (11, I.incomeSalaryNov)] as [(Int, UUID?)] {
            receipt(at(2026, m, 20, 8, 0), IncomeSource.salary.rawValue, t("公司", "Work"), pence: -320000,
                    kind: .income, source: ReceiptSource.bill, id: id)
        }
        receipt(at(2026, 10, 3, 6, 0), IncomeSource.interest.rawValue, t("Monzo · 活期", "Monzo · current account"),
                pence: -400, kind: .income, id: I.incomeInterestOct, online: true)
        receipt(at(2026, 11, 3, 6, 0), IncomeSource.interest.rawValue, t("Monzo · 活期", "Monzo · current account"),
                pence: -420, kind: .income, id: I.incomeInterestNov, online: true)
        receipt(at(2026, 11, 10, 18, 20), IncomeSource.transfer.rawValue, t("妈妈", "Mum"), pence: -20000,
                note: t("生日快乐", "happy birthday"), kind: .income, id: I.incomeTransferMum, online: true)

        // 金库存取（正存负取）：日本机票 50 + 300 − 150 + 300 + 300 = £800；应急 1,000 + 500 − 150 = £1,350；合计 £2,150。
        let japan = t("日本机票", "Japan flights"), emergency = t("应急", "Emergency")
        receipt(at(2026, 8, 20, 9, 0), bank, emergency, pence: 100000, kind: .savingsDeposit, vaultGoalID: I.goalEmergency)
        receipt(at(2026, 9, 20, 9, 0), bank, emergency, pence: 50000, kind: .savingsDeposit, vaultGoalID: I.goalEmergency)
        receipt(at(2026, 9, 30, 20, 30), bank, japan, pence: 5000, kind: .savingsDeposit, vaultGoalID: I.goalJapan)
        receipt(at(2026, 10, 20, 8, 1), bank, japan, pence: 30000, kind: .savingsDeposit, source: ReceiptSource.autoSave,
                vaultGoalID: I.goalJapan)
        receipt(at(2026, 10, 25, 14, 0), bank, japan, pence: -15000, kind: .savingsDeposit, vaultGoalID: I.goalJapan)
        receipt(at(2026, 11, 2, 9, 30), bank, emergency, pence: -15000, note: t("修车", "car repair"),
                kind: .savingsDeposit, vaultGoalID: I.goalEmergency)
        receipt(at(2026, 11, 8, 21, 0), bank, japan, pence: 30000, note: t("省下的外卖钱", "takeaway money saved"),
                kind: .savingsDeposit, vaultGoalID: I.goalJapan)
        autoSaveNovID = receipt(at(2026, 11, 20, 8, 1), bank, japan, pence: 30000, kind: .savingsDeposit,
                                source: ReceiptSource.autoSave, vaultGoalID: I.goalJapan).id

        // 欠条：别人欠我 4 张 £286（阿明 24 · 小周 24 · 小李 200 · 公司 38）；我欠小王 £300；本月收回 Sam £24。
        let aaNote = t("Nando's 晚饭 · 四人平分", "Nando's dinner · split four ways")
        let aaTime = at(2026, 11, 22, 19, 40)
        receipt(aaTime, bank, t("阿明", "Ming"), pence: 2400, note: aaNote, kind: .loanOut,
                source: ReceiptSource.keeper, id: I.iouMing, splitSourceID: I.aaMine)
        receipt(aaTime, bank, t("小周", "Zhou"), pence: 2400, note: aaNote, kind: .loanOut,
                source: ReceiptSource.keeper, id: I.iouZhou, splitSourceID: I.aaMine)
        let samPaid = at(2026, 11, 23, 18, 5)
        receipt(aaTime, bank, "Sam", pence: 2400, note: aaNote, kind: .loanOut, source: ReceiptSource.keeper,
                id: I.iouSam, settledAt: samPaid, splitSourceID: I.aaMine)
        receipt(samPaid, bank, "Sam", pence: -2400, note: t("转账收到了", "transfer received"), kind: .loanRepay,
                source: ReceiptSource.settlement, id: I.iouSamRepaid, settledAt: samPaid)
        // 备注照稿图 0a10f38d 的 20：指对方写名字、不用「他」（RULINGS F7-31）；英文 i18n-en-7.js。
        receipt(at(2026, 11, 20, 18, 30), bank, t("小李", "Li"), pence: 20000,
                note: t("借给小李的 · 说月底还", "Lent to Li · back by month end"), kind: .loanOut,
                source: ReceiptSource.keeper, id: I.iouLi)
        receipt(at(2026, 11, 2, 13, 0), bank, t("小王", "Wang"), pence: -50000, kind: .loanOut, id: I.iouWangBorrowed)
        receipt(at(2026, 11, 15, 12, 0), bank, t("小王", "Wang"), pence: 20000, kind: .loanRepay, id: I.iouWangRepaid)
        // 报销：留在出行铺（48 屏「当时从出行铺挪进了钱庄」= 档位挪进钱庄，店名不动），贴了税（65）。
        receipt(at(2026, 11, 19, 9, 10), "Travel", "Uber", pence: 3800, note: zhNote("出差"), kind: .reimbursable,
                source: ReceiptSource.keeper, id: I.claimUber, tax: true, taxNote: zhNote("出差"))   // 65「出行 · 出差 · 报销了，导出时单列」
    }

    // MARK: - 日元街（25 屏：10.03 起 5 天 ¥58,900 · 23 张；10.07 当天 6 张 ¥12,480）

    private func buildYen() {
        func yen(_ d: Int, _ h: Int, _ m: Int, _ shop: String, _ merchant: String, _ amount: Int, _ note: String?) {
            let tx = receipt(at(2026, 10, d, h, m), shop, merchant, pence: amount, note: note, currency: MockupFixture.debugStreetCurrency ?? "JPY", minorUnits: 1)
            MockupLongSum.keepAsIs(tx.id)   // 调试口子 `-STLongSum JPY`：日元街本来就是日元，不跟着放大
        }
        // 10.07（25 屏今天的小票，逐张照抄）。
        yen(7, 7, 50, "Grocery", t("セブン-イレブン", "7-Eleven"), 480, t("早饭", "breakfast"))
        yen(7, 9, 10, "Travel", t("JR 山手线", "JR Yamanote Line"), 1280, "Suica")
        yen(7, 12, 30, "Food", t("一兰", "Ichiran"), 1180, t("拉面", "ramen"))
        yen(7, 15, 0, "Fun", "teamLab", 3800, t("门票", "tickets"))
        yen(7, 18, 40, "Shopping", t("ドン・キホーテ", "Don Quijote"), 5420, t("伴手礼", "gifts"))
        yen(7, 20, 10, "Food", t("居酒屋", "Izakaya"), 320, t("和朋友", "with friends"))
        // 10.03–10.06 另 17 张 ¥46,420。
        yen(3, 12, 0, "Food", t("寿司郎", "Sushiro"), 4800, nil)
        yen(4, 19, 30, "Food", t("烧肉", "Yakiniku"), 7600, t("和朋友", "with friends"))
        yen(5, 12, 20, "Food", t("吉野家", "Yoshinoya"), 2100, nil)
        yen(6, 19, 0, "Food", t("居酒屋", "Izakaya"), 4700, nil)
        yen(3, 9, 0, "Travel", "Skyliner", 2580, nil)
        yen(3, 17, 0, "Travel", t("JR 山手线", "JR Yamanote Line"), 600, "Suica")
        yen(4, 10, 0, "Travel", t("东京地铁", "Tokyo Metro"), 600, "Suica")
        yen(4, 16, 0, "Travel", t("东京地铁", "Tokyo Metro"), 600, "Suica")
        yen(5, 9, 30, "Travel", t("JR 山手线", "JR Yamanote Line"), 600, "Suica")
        yen(6, 10, 0, "Travel", t("东京地铁", "Tokyo Metro"), 600, "Suica")
        yen(3, 22, 0, "Grocery", t("罗森", "Lawson"), 560, nil)
        yen(5, 8, 0, "Grocery", t("全家", "FamilyMart"), 620, nil)
        yen(6, 8, 10, "Grocery", t("セブン-イレブン", "7-Eleven"), 480, nil)
        yen(4, 15, 0, "Shopping", t("Bic Camera", "Bic Camera"), 11000, nil)
        yen(5, 14, 0, "Fun", t("东京塔", "Tokyo Tower"), 7140, t("门票", "tickets"))
        yen(4, 8, 30, "Coffee", t("星巴克", "Starbucks"), 920, nil)
        yen(6, 8, 30, "Coffee", "Doutor", 920, nil)
    }

    // MARK: - 日结单 + 封（收摊 21 / 23 天：9 号没登记、23 号忘了收；封一共 86）

    private func buildDayClosesAndSeals() {
        // 11 月：1–8、10–22 收了摊，每张日结单一个封。
        for d in Array(1...8) + Array(10...22) {
            let day = at(2026, 11, d)
            let key = StreetClock.dayKey(day)
            let receipts = shopReceiptsByDay[key] ?? []
            let totalPence = receipts.reduce(0) { $0 + Int(($1.amount * 100).rounded()) }
            let closedAt = at(2026, 11, d, 22, 5)
            let close = DayClose(dayKey: key, closedAt: closedAt, isLate: false, receiptCount: receipts.count,
                                 totals: receipts.isEmpty ? [] : [CurrencyTotal(currency: gbp, total: Double(totalPence) / 100)])
            let seal = Award(kind: .seal, earnedAt: closedAt, dayKey: key, sourceID: close.id)
            close.sealAwardID = seal.id
            context.insert(close)
            context.insert(seal)
            dayCloses[key] = close
        }
        // 8–10 月的封（65 枚，没有逐日日结单行 —— 那几期的收摊天数在月结单上）：10 月 31 天、9 月 26 天、8 月最后 8 天。
        var older: [Date] = []
        for d in 1...31 { older.append(at(2026, 10, d, 22, 10)) }
        for d in 1...30 where ![3, 12, 19, 27].contains(d) { older.append(at(2026, 9, d, 22, 10)) }
        for d in 24...31 { older.append(at(2026, 8, d, 22, 10)) }
        for when in older { context.insert(Award(kind: .seal, earnedAt: when)) }
    }

    // MARK: - 章（stamp + noteStamp 一共 1,318；今天 3 个）

    private func buildStamps() {
        // 今天：三张各一个章（01「3 个章」）。
        // ⚠️ 挂在小票上的章，`dayKey` 记小票那一天（补记的 Nando's 是今天 09:12 记的，章算 11.23 —— 否则今天会是 4 个章）。
        let todayKey = StreetClock.dayKey(at(2026, 11, 24))
        for tx in shopReceiptsByDay[todayKey] ?? [] {
            let a = Award(kind: .stamp, earnedAt: tx.createdAt, dayKey: todayKey, sourceID: tx.id)
            context.insert(a)
            awardsByReceipt[tx.id, default: []].append(a.id)
        }
        // 08.01–11.23（115 天）：1,315 个 —— 每天 11 个，前 50 天各多 1 个；先挂到当天的小票上（一张一个），其余是稿图数据。
        let start = at(2026, 8, 1)
        for index in 0..<115 {
            guard let day = StreetClock.calendar.date(byAdding: .day, value: index, to: start) else { continue }
            let key = StreetClock.dayKey(day)
            var quota = index < 50 ? 12 : 11
            for tx in (shopReceiptsByDay[key] ?? []) where quota > 0 && tx.amount > 0 {
                let a = Award(kind: .stamp, earnedAt: tx.createdAt, dayKey: key, sourceID: tx.id)
                context.insert(a)
                awardsByReceipt[tx.id, default: []].append(a.id)
                quota -= 1
                if quota > 0, tx.note != nil, tx.currencyCode == gbp {   // 日元街每张只一个章（25 屏 6 张 6 个章）
                    let n = Award(kind: .noteStamp, earnedAt: tx.createdAt, dayKey: key, sourceID: tx.id)
                    context.insert(n)
                    awardsByReceipt[tx.id, default: []].append(n.id)
                    quota -= 1
                }
            }
            let base = StreetClock.calendar.date(bySettingHour: 21, minute: 0, second: 0, of: day) ?? day
            for k in 0..<max(quota, 0) {
                context.insert(Award(kind: .stamp, earnedAt: base.addingTimeInterval(Double(k)), dayKey: key))
            }
        }
    }

    // MARK: - 月结单（架上 10 张：1–10 月；8–10 月照 10 / 11 屏，1–7 月按小票算）+ 结 / 满 / 守

    private func buildStatements() {
        let I = MockupFixture.IDs.self
        func line(_ shop: String, _ count: Int, _ total: Double) -> MonthStatement.Line {
            MonthStatement.Line(shop: shop, count: count, total: total)
        }
        let oct = MonthStatement(id: I.statementOct, periodKey: MockupFixture.periodKey(2026, 10), currencyCode: gbp,
                                 periodStart: at(2026, 10, 1, 0, 0), periodEnd: at(2026, 11, 1, 0, 0),
                                 generatedAt: at(2026, 11, 1, 0, 5), total: 2140, receiptCount: 86,
                                 closedDays: 31, daysInPeriod: 31,
                                 lines: [line("Food", 28, 388), line("Coffee", 19, 96), line("Grocery", 12, 226),
                                         line("Travel", 16, 88), line("Shopping", 4, 79), line("Fun", 3, 35),
                                         line("Home", 1, 1200), line("Subs", 1, 28)],
                                 powerAmount: 1200, isFull: true, isHeld: true, isSaved: false,
                                 remark: t("10 月是记得最全的一个月，31 天都收了摊。电力守住了，剩 £288，月结单上盖了「守住」章。咖啡 19 次和 9 月一样，吃饭少了 £120，大头还是房租。",
                                           "Oct was your most complete month: closed up all 31 days. Power held with £288 left, so the statement gets a HELD seal. Coffee 19 visits, same as Sep; food down £120; rent is still the big one."))
        let sep = MonthStatement(id: I.statementSep, periodKey: MockupFixture.periodKey(2026, 9), currencyCode: gbp,
                                 periodStart: at(2026, 9, 1, 0, 0), periodEnd: at(2026, 10, 1, 0, 0),
                                 generatedAt: at(2026, 10, 1, 0, 5), total: 2490, receiptCount: 79,
                                 closedDays: 26, daysInPeriod: 30,
                                 lines: [line("Food", 24, 508), line("Coffee", 19, 91.40), line("Grocery", 13, 251.60),
                                         line("Travel", 12, 112), line("Shopping", 5, 207), line(gymName, 2, 60),
                                         line(petsName, 1, 32), line("Home", 1, 1200), line("Subs", 2, 28)],
                                 powerAmount: 1200, isFull: false, isHeld: false, isSaved: false,
                                 remark: t("搬家那个月。", "Moving month."))
        let aug = MonthStatement(id: I.statementAug, periodKey: MockupFixture.periodKey(2026, 8), currencyCode: gbp,
                                 periodStart: at(2026, 8, 1, 0, 0), periodEnd: at(2026, 9, 1, 0, 0),
                                 generatedAt: at(2026, 9, 1, 0, 5), total: 1870, receiptCount: 55,
                                 closedDays: 30, daysInPeriod: 31,
                                 lines: [line("Food", 14, 260), line("Coffee", 15, 70), line("Grocery", 9, 168),
                                         line("Travel", 11, 64), line("Shopping", 1, 30), line(petsName, 2, 50),
                                         line("Home", 1, 1200), line("Subs", 2, 28)],
                                 powerAmount: 1200, isFull: false, isHeld: true, isSaved: false,
                                 remark: t("最安静的一个月。", "The quietest month."))
        for s in [oct, sep, aug] { context.insert(s) }
        // 结 / 满 / 守（「1 个满月」= 10 月）。
        let awardPlan: [(MonthStatement, [AwardKind])] = [(aug, [.monthClose, .monthHeld]), (sep, [.monthClose]),
                                                          (oct, [.monthClose, .monthFull, .monthHeld])]
        for (s, kinds) in awardPlan {
            for k in kinds {
                context.insert(Award(kind: k, earnedAt: s.generatedAt, periodKey: s.periodKey, sourceID: s.id))
            }
        }
        // 1–7 月：开街之前的月份（导入的账），按小票算；没有收摊、没有电力。
        for m in 1...7 {
            let start = at(2026, m, 1, 0, 0)
            let end = at(2026, m + 1, 1, 0, 0)
            let s = computedStatement(periodKey: MockupFixture.periodKey(2026, m), start: start, end: end)
            context.insert(s)
        }
    }

    /// 按库里的小票算一张月结单（只算店里的小票：entryKind == nil、主币种）。
    func computedStatement(periodKey: String, start: Date, end: Date,
                           closedDays: Int = 0, powerAmount: Double? = nil) -> MonthStatement {
        let rows = ((try? context.fetch(FetchDescriptor<Transaction>())) ?? []).filter {
            $0.entryKind == nil && $0.currencyCode == gbp && $0.date >= start && $0.date < end
        }
        var byShop: [String: (count: Int, pence: Int)] = [:]
        for r in rows {
            let pence = Int((r.amount * 100).rounded())
            byShop[r.category, default: (0, 0)].count += 1
            byShop[r.category, default: (0, 0)].pence += pence
        }
        let lines = byShop.map { MonthStatement.Line(shop: $0.key, count: $0.value.count, total: Double($0.value.pence) / 100) }
        let totalPence = byShop.values.reduce(0) { $0 + $1.pence }
        let days = StreetClock.calendar.dateComponents([.day], from: start, to: end).day ?? 30
        return MonthStatement(periodKey: periodKey, currencyCode: gbp, periodStart: start, periodEnd: end,
                              generatedAt: end.addingTimeInterval(300), total: Double(totalPence) / 100,
                              receiptCount: rows.count, closedDays: closedDays, daysInPeriod: days,
                              lines: lines, powerAmount: powerAmount)
    }

    /// 62 / 63 变体：月结单换成 20 号起算的 10 张（9.20 期 / 10.20 期照 63 屏），本期电力 £1,200。
    func replaceStatementsWithBillingDay20() throws {
        for s in try context.fetch(FetchDescriptor<MonthStatement>()) { context.delete(s) }
        for p in try context.fetch(FetchDescriptor<PowerPlan>()) { context.delete(p) }
        for m in 1...8 {
            let s = computedStatement(periodKey: String(format: "2026-%02d-20", m),
                                      start: at(2026, m, 20, 0, 0), end: at(2026, m + 1, 20, 0, 0))
            context.insert(s)
        }
        func line(_ shop: String, _ count: Int, _ total: Double) -> MonthStatement.Line {
            MonthStatement.Line(shop: shop, count: count, total: total)
        }
        context.insert(MonthStatement(periodKey: "2026-09-20", currencyCode: gbp, periodStart: at(2026, 9, 20, 0, 0),
                                      periodEnd: at(2026, 10, 20, 0, 0), generatedAt: at(2026, 10, 20, 0, 5),
                                      total: 2410, receiptCount: 81, closedDays: 27, daysInPeriod: 30,
                                      lines: [line("Home", 1, 1200), line("Food", 24, 452), line("Grocery", 13, 238),
                                              line("Shopping", 5, 190), line("Travel", 13, 104), line("Coffee", 19, 94),
                                              line("Subs", 2, 28), line(gymName, 2, 60), line("Fun", 2, 44)],
                                      powerAmount: 1200, isFull: false, isHeld: false,
                                      remark: t("搬家那一期。", "Moving period.")))
        context.insert(MonthStatement(periodKey: "2026-10-20", currencyCode: gbp, periodStart: at(2026, 10, 20, 0, 0),
                                      periodEnd: at(2026, 11, 20, 0, 0), generatedAt: at(2026, 11, 20, 0, 5),
                                      total: 2180, receiptCount: 88, closedDays: 29, daysInPeriod: 31,
                                      lines: [line("Home", 1, 1200), line("Food", 27, 404), line("Grocery", 12, 232),
                                              line("Coffee", 20, 98), line("Travel", 17, 92), line("Shopping", 5, 89),
                                              line("Fun", 4, 45), line("Subs", 2, 20)],
                                      powerAmount: 1200, isFull: false, isHeld: true,
                                      remark: nil))
        context.insert(PowerPlan(periodKey: "2026-11-20", currencyCode: gbp, amount: 1200,
                                 setAt: at(2026, 11, 20, 8, 5), setBy: PowerPlan.setByMe))
    }

    // MARK: - 往期电力（8–10 月都设了 £1,200；11 月默认不设 = 01 看看派，02 走 seedPowerPlan）

    private func buildPowerPlans() {
        for m in 8...10 {
            context.insert(PowerPlan(periodKey: MockupFixture.periodKey(2026, m), currencyCode: gbp, amount: 1200,
                                     setAt: at(2026, m, 1, 8, 30), setBy: PowerPlan.setByMe))
        }
    }

    // MARK: - 告示（09：本周三张）

    private func buildBulletin() {
        let I = MockupFixture.IDs.self
        let week = StreetClock.weekKey(MockupFixture.now)
        let created = at(2026, 11, 23, 0, 5)
        context.insert(BulletinTask(id: I.taskCloseAllWeek, weekKey: week, templateKey: "closeAllWeek",
                                    titleZh: "七天都收摊", titleEn: "Close up all seven days",
                                    detailZh: "补收的也算 · 周日结算", detailEn: "late closes count · settles Sunday",
                                    goal: 7, progress: 5, rewardItemID: "lights", isAI: false, createdAt: created))
        context.insert(BulletinTask(id: I.taskNotes, weekKey: week, templateKey: "noteReceipts",
                                    titleZh: "给 10 张小票写一句", titleEn: "Add a note to 10 receipts",
                                    detailZh: "写了一句的小票以后好找", detailEn: "receipts with notes are easier to find",
                                    goal: 10, progress: 6, rewardItemID: nil, isAI: false, createdAt: created))
        context.insert(BulletinTask(id: I.taskAI, weekKey: week, templateKey: BulletinTask.aiTemplateKey,
                                    titleZh: "补上没写店名的 3 张", titleEn: "Add the place to 3 receipts",
                                    detailZh: "上周有 3 张小票只有金额，所以出这题",
                                    detailEn: "last week 3 receipts had only an amount, hence this one",
                                    goal: 3, progress: 1, rewardItemID: nil, isAI: true, createdAt: created))
    }

    // MARK: - 街上的东西（22：有了 11 / 32，挂着 6 件；灯串 2 / 4）

    private func buildItems() {
        struct S { let id: String; let owned: Date?; let month: String?; let lit: Int; let slot: StreetSlot? }
        let rows: [S] = [
            S(id: "lights", owned: nil /* 只亮了 2 / 4，还没到手（E4 指出，总控 11-09 改） */, month: "2026-11", lit: 2, slot: .sky),
            S(id: "bunting", owned: at(2026, 8, 31, 23, 59), month: "2026-08", lit: 4, slot: nil),
            S(id: "lampC", owned: at(2026, 8, 5, 21, 0), month: nil, lit: 0, slot: nil),
            S(id: "lampG", owned: at(2026, 10, 31, 23, 59), month: "2026-10", lit: 4, slot: .lamp),
            S(id: "lampB", owned: at(2026, 11, 14, 21, 0), month: nil, lit: 0, slot: nil),
            S(id: "bench", owned: at(2026, 8, 13, 21, 0), month: nil, lit: 0, slot: .groundLeft),
            S(id: "postbox", owned: at(2026, 9, 12, 21, 0), month: nil, lit: 0, slot: .groundRight),
            S(id: "plant", owned: at(2026, 8, 27, 21, 0), month: nil, lit: 0, slot: .window),
            S(id: "books", owned: at(2026, 9, 22, 22, 10), month: nil, lit: 0, slot: nil),
            S(id: "neonOpen", owned: at(2026, 9, 30, 21, 0), month: nil, lit: 0, slot: nil),
            S(id: "plaqueE", owned: at(2026, 11, 1, 0, 5), month: nil, lit: 0, slot: .plaque),
            // 没拿到但有进度的：黑板牌「9 月 · 3 / 4 · 明年再来」。
            S(id: "aboard", owned: nil, month: "2026-09", lit: 3, slot: nil),
        ]
        for r in rows {
            context.insert(StreetItemState(itemID: r.id, ownedAt: r.owned, monthKey: r.month, litSegments: r.lit,
                                           slot: r.slot?.rawValue, updatedAt: r.owned ?? at(2026, 9, 30, 23, 59)))
        }
    }

    // MARK: - 保修柜（67：6 件在保 £1,689 + 2 件过保）

    private func buildWarranties() {
        let I = MockupFixture.IDs.self
        struct W { let id: UUID; let zh: String; let en: String; let shop: String; let y: Int; let m: Int; let d: Int
                   let years: Int; let pence: Int; let serial: String?; let archived: Bool }
        let rows: [W] = [
            W(id: I.warrantyBosch, zh: "洗衣机 · Bosch", en: "Washing machine · Bosch", shop: "Home",
              y: 2025, m: 1, d: 14, years: 2, pence: 44900, serial: "WAT28400GB", archived: false),
            W(id: I.warrantyDyson, zh: "吸尘器 · Dyson", en: "Vacuum · Dyson", shop: "Home",
              y: 2025, m: 9, d: 5, years: 2, pence: 39900, serial: nil, archived: false),
            W(id: I.warrantyKeyboard, zh: "键盘 · Apple", en: "Keyboard · Apple", shop: "Shopping",
              y: 2026, m: 11, d: 3, years: 1, pence: 8900, serial: nil, archived: false),
            W(id: I.warrantySony, zh: "耳机 · Sony", en: "Headphones · Sony", shop: "Shopping",
              y: 2026, m: 3, d: 12, years: 2, pence: 24900, serial: nil, archived: false),
            W(id: I.warrantyRiceCooker, zh: "电饭煲", en: "Rice cooker", shop: "Home",
              y: 2026, m: 6, d: 20, years: 2, pence: 12000, serial: nil, archived: false),
            W(id: I.warrantyDell, zh: "显示器 · Dell", en: "Monitor · Dell", shop: "Shopping",
              y: 2026, m: 8, d: 30, years: 3, pence: 38300, serial: nil, archived: false),
            W(id: I.warrantyOldPhone, zh: "旧手机", en: "Old phone", shop: "Shopping",
              y: 2023, m: 9, d: 22, years: 2, pence: 79900, serial: nil, archived: true),
            W(id: I.warrantyOldHeadphones, zh: "旧耳机", en: "Old headphones", shop: "Shopping",
              y: 2024, m: 2, d: 3, years: 1, pence: 19900, serial: nil, archived: true),
        ]
        for w in rows {
            let bought = at(w.y, w.m, w.d, 12, 0)
            let until = at(w.y + w.years, w.m, w.d, 12, 0)
            let remind = StreetClock.calendar.date(byAdding: .month, value: -1, to: until)
            context.insert(WarrantyItem(id: w.id, name: t(w.zh, w.en), boughtOn: bought, until: until,
                                        serialNumber: w.serial, photoFileName: nil, transactionID: nil,
                                        shopName: w.shop, price: Double(w.pence) / 100, currencyCode: gbp,
                                        remindAt: remind, archivedAt: w.archived ? until : nil,
                                        createdAt: w.archived ? bought : at(2026, 8, 1, 10, 30)))
        }
    }

    // MARK: - 回执（52：20 条，最早 11.18；掌柜做的 8 · 我做的 9 · 自动 3 —— 记了星巴克之后变成 9 · 8 · 3）

    private func buildHistory() {
        let I = MockupFixture.IDs.self
        let txs = (try? context.fetch(FetchDescriptor<Transaction>())) ?? []
        func tx(_ id: UUID) -> Transaction? { txs.first { $0.id == id } }
        func findReceipt(_ d: Int, _ merchant: String) -> Transaction? {
            let key = StreetClock.dayKey(at(2026, 11, d))
            return shopReceiptsByDay[key]?.first { $0.merchant == zhMerchant(merchant) }
        }
        func addPlan(_ t: Transaction?) -> (UndoPlan?, [UUID], [UUID]) {
            guard let t else { return (nil, [], []) }
            let awards = awardsByReceipt[t.id] ?? []
            return (UndoPlan(.deleteTransaction(id: t.id), .revokeAwards(awards)), [t.id], awards)
        }
        func closePlan(_ d: Int) -> (UndoPlan?, [UUID], [UUID]) {
            let key = StreetClock.dayKey(at(2026, 11, d))
            guard let c = dayCloses[key] else { return (nil, [], []) }
            let seals = c.sealAwardID.map { [$0] } ?? []
            return (UndoPlan(.deleteDayClose(dayKey: key), .revokeAwards(seals)), [c.id], seals)
        }
        func put(_ date: Date, _ actor: ChangeActor, _ kind: ChangeKind, _ title: (String, String),
                 _ detail: (String, String)?, _ plan: (UndoPlan?, [UUID], [UUID]), undoneAt: Date? = nil) {
            let payload = plan.0.flatMap { try? JSONEncoder().encode($0) }
            context.insert(ChangeRecord(at: date, actor: actor.rawValue, kind: kind.rawValue,
                                        titleZh: title.0, titleEn: title.1,
                                        detailZh: detail?.0, detailEn: detail?.1, payload: payload,
                                        entityIDs: plan.1, awardIDs: plan.2, undoable: plan.0 != nil,
                                        undoneAt: undoneAt))
        }
        let none: (UndoPlan?, [UUID], [UUID]) = (nil, [], [])

        put(at(2026, 11, 24, 13, 30), .me, .addReceipt, ("记了 TfL £6.70", "Logged TfL £6.70"),
            ("出行铺 · 点招牌自己填", "Travel shop · tapped the sign"), addPlan(tx(I.todayTfL)))
        put(at(2026, 11, 24, 12, 40), .me, .addReceipt, ("记了 Tesco £38.20", "Logged Tesco £38.20"),
            ("日用铺 · 写了一句 · 2 个章", "Grocery shop · with a note · 2 stamps"), addPlan(tx(I.todayTesco)))
        put(at(2026, 11, 24, 9, 12), .keeper, .addReceipt, ("补记 Nando's £24.50", "Late: Nando's £24.50"),
            ("吃饭铺 · 记在 11.23 ·「Nando's 昨天 24.5」", "Food shop · dated 23 Nov · \"Nando's yesterday 24.5\""),
            addPlan(tx(I.yesterdayNandos)))
        put(at(2026, 11, 24, 8, 12), .me, .addReceipt, ("记了 星巴克 £4.60", "Logged Starbucks £4.60"),
            ("咖啡铺 · 点招牌自己填", "Coffee shop · tapped the sign"), addPlan(tx(I.todayStarbucks)))
        put(at(2026, 11, 23, 21, 2), .me, .addReceipt, ("记了 Zara 退款 +£35.00", "Logged Zara refund +£35.00"),
            ("买买铺 · 退款回来", "Shopping shop · refund"), addPlan(tx(I.yesterdayZara)))
        put(at(2026, 11, 23, 20, 15), .me, .addReceipt, ("记了 Amazon £59.00", "Logged Amazon £59.00"),
            ("买买铺 · 线上", "Shopping shop · online"), addPlan(tx(I.yesterdayAmazon)))
        put(at(2026, 11, 22, 22, 5), .me, .closeDay, ("收摊 11.22 · 3 张 · £31.00", "Closed up 22 Nov · 3 receipts · £31.00"),
            nil, closePlan(22))
        var aaPlan = addPlan(tx(I.aaMine))
        let debts = [I.iouMing, I.iouZhou, I.iouSam]
        aaPlan.0?.ops.append(contentsOf: debts.map { UndoOp.deleteTransaction(id: $0) })
        aaPlan.1.append(contentsOf: debts)
        put(at(2026, 11, 22, 19, 40), .keeper, .addReceipt, ("AA · Nando's £96", "Split · Nando's £96"),
            ("吃饭铺 £24 + 欠条 ×3 ·「Nando's 96 四个人 AA」", "Food £24 + IOU ×3 · \"Nando's 96 split four ways\""), aaPlan)
        if let coffee = shops["Coffee"] {
            var before = CategorySnapshot(coffee)
            before.monthlyLimit = 100
            put(at(2026, 11, 22, 10, 30), .keeper, .setLimit, ("改额度 咖啡铺 £100 → £120", "Limit: Coffee £100 → £120"),
                ("「额度改成 120」", "\"make the limit 120\""), (UndoPlan(.patchCategory(before: before)), [], []))
        }
        put(at(2026, 11, 21, 22, 5), .me, .closeDay, ("收摊 11.21 · 2 张 · £30.00", "Closed up 21 Nov · 2 receipts · £30.00"),
            nil, closePlan(21))
        put(at(2026, 11, 21, 16, 5), .keeper, .addReceipt, ("记了 Boots £25.40", "Logged Boots £25.40"),
            ("日用铺 · 掌柜带路「Boots 25.4」", "Grocery shop · Keeper, from \"Boots 25.4\""), addPlan(findReceipt(21, "Boots")))
        put(at(2026, 11, 21, 15, 40), .me, .mergeShops, ("合并 宠物铺 → 日用铺", "Merged Pets → Grocery"),
            ("3 张搬过去 · 当天又撤销了", "3 moved · undone the same day"),
            (UndoPlan(.recategorize(fromShop: "Grocery", toShop: petsName, receiptIDs: petsReceiptIDs)), petsReceiptIDs, []),
            undoneAt: at(2026, 11, 21, 18, 0))
        put(at(2026, 11, 20, 19, 15), .keeper, .addReceipt, ("记了 楼下面馆 £42.40", "Logged Noodle bar £42.40"),
            ("吃饭铺 · 掌柜带路「楼下面馆 42.4」", "Food shop · Keeper, from \"Noodle bar 42.4\""),
            addPlan(findReceipt(20, "楼下面馆")))
        put(at(2026, 11, 20, 18, 30), .keeper, .addIOU, ("借给小李 £200", "Lent Li £200"),
            ("钱庄 · 借出 ·「借给小李 200」", "Bank · lent · \"lend Li 200\""),
            (UndoPlan(.deleteTransaction(id: I.iouLi)), [I.iouLi], []))
        var salaryIDs = [I.incomeSalaryNov]
        if let save = autoSaveNovID { salaryIDs.append(save) }
        put(at(2026, 11, 20, 8, 0), .auto, .addIncome, ("工资 +£3,200 · 存 £300", "Salary +£3,200 · saved £300"),
            ("钱庄 · 固定进账 · 自动存到日本机票", "Bank · fixed income · auto-saved to Japan flights"),
            (UndoPlan(ops: salaryIDs.map { UndoOp.deleteTransaction(id: $0) }), salaryIDs, []))
        if let uber = tx(I.claimUber) {
            var before = TransactionSnapshot(uber)
            before.entryKind = nil
            put(at(2026, 11, 19, 18, 0), .keeper, .addSticker, ("报销 Uber £38 → 钱庄", "Claim: Uber £38 → Bank"),
                ("从出行铺挪进钱庄 ·「Uber 38 报销」", "moved from Travel to the Bank · \"Uber 38 claim\""),
                (UndoPlan(.patchTransaction(before: before)), [uber.id], []))
        }
        put(at(2026, 11, 18, 21, 0), .auto, .editWarranty, ("排好保修提醒 · 洗衣机", "Warranty reminder set · Washing machine"),
            ("01.14 到期 · 12.14 提一句", "expires 14 Jan · reminder 14 Dec"), none)
        put(at(2026, 11, 18, 12, 40), .keeper, .addReceipt, ("记了 Pret £19.40", "Logged Pret £19.40"),
            ("吃饭铺 · 掌柜带路「Pret 19.4」", "Food shop · Keeper, from \"Pret 19.4\""), addPlan(findReceipt(18, "Pret")))
        put(at(2026, 11, 18, 9, 0), .auto, .hangItem, ("灯串亮了第 2 段", "Lights: part 2 lit"),
            ("告示 · 上周七天都收摊", "Board · closed up all last week"), none)
        put(at(2026, 11, 18, 8, 10), .me, .addReceipt, ("记了 星巴克 £4.60", "Logged Starbucks £4.60"),
            ("咖啡铺 · 点招牌自己填", "Coffee shop · tapped the sign"), addPlan(findReceipt(18, "星巴克")))
    }
}
