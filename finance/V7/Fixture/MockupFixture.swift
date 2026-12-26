//
//  MockupFixture.swift
//  finance · v7 夹具（P0-C1，契约 §1.4）
//
//  稿图数据集：今天 = 2026-11-24（周二）09:41，主币种 GBP，结账日 1 号。
//  `-v7Fixture mockup` 时 `SharedModelContainer` 用内存库并在第一次建容器时 `apply(settings:)` + `seed(into:)`；
//  屏幕组的 `prepare` 再按需调下面几个「变体」入口（电力 / 记了星巴克之后 / 电费到日子 / 结账日 20 号）。
//
//  原则（每一组数字的来源屏与落点写在 docs/v7/FIXTURE.md）：
//  · 屏上的数字由**各表的行数 / 求和**算出来，不写死在任何地方；
//  · 稿图之间互相矛盾时以 01 / 02 / 10 / 11 屏为准；章 / 封是「稿图数据」，行数不必和小票张数一致；
//  · 金额在这里一律用**整数便士**算，落库才换成 Double —— 合计逐分对得上；
//  · 只写数据，不调任何引擎（引擎是 P1 的活）；写库直接 `insert`（夹具不走 TransactionManager 的副作用：
//    自动备份、幂等守卫、学规则）；
//  · 商家名 / 备注按种的那一刻的语言写（中文稿「星巴克」、英文稿「Starbucks」，词典 i18n-en-*.js）；
//    店名照库的口径存规范名，显示交给 `ShopNaming`。
//  · 幂等：`seed` 先清空 13 张表再种。
//

import Foundation
import SwiftData

enum MockupFixture {

    // MARK: - 常量

    /// 稿图那一刻：2026-11-24（周二）09:41，本地时区（`StreetClock.calendar.timeZone`）。
    static var now: Date { V7LaunchOptions.mockupNow }
    /// 主币种。
    static var currency: String { MockupLongSum.currencyCode }   // 调试口子 `-STLongSum`（MockupLongSum.swift）：Release 恒 "GBP"
    /// SINCE 08.01（01 屏牌子「SINCE 08.01 · 116 天」）。
    static var firstOpenAt: Date { date(2026, 8, 1, 10, 0) }
    /// 种数据用的语言：`-v7Lang` 优先，否则跟 App。
    static var defaultLang: String { V7LaunchOptions.appLanguage ?? AppLanguage.current }

    /// 屏幕组要点名的那几行（固定 UUID，`-v7Screen` 的 prepare 直接拿）。
    enum IDs {
        // 今天三张 + 昨天三张 + AA（01 / 14 / 18 / 19）
        static let todayStarbucks = fixed(101)
        static let todayTesco = fixed(102)
        static let todayTfL = fixed(103)
        static let yesterdayNandos = fixed(104)     // 14「一张小票（补记的）」
        static let yesterdayAmazon = fixed(105)
        static let yesterdayZara = fixed(106)
        static let aaMine = fixed(107)              // 11.22 Nando's 我的那份 £24
        static let afterStarbucks = fixed(108)      // 14:03 星巴克 £32（变体 seedAfterKeeperEntry）
        // 钱庄 · 欠条（20 / 37 / 48）
        static let iouMing = fixed(201)
        static let iouZhou = fixed(202)
        static let iouSam = fixed(203)
        static let iouSamRepaid = fixed(204)
        static let iouLi = fixed(205)
        static let iouWangBorrowed = fixed(206)
        static let iouWangRepaid = fixed(207)
        static let claimUber = fixed(208)
        // 钱庄 · 进账（42）
        static let incomeSalaryNov = fixed(301)
        static let incomeTransferMum = fixed(302)
        static let incomeInterestNov = fixed(303)
        static let incomeSalaryOct = fixed(304)
        static let incomeInterestOct = fixed(305)
        // 钱庄 · 金库（43 / 44 / 46）
        static let goalJapan = fixed(401)
        static let goalEmergency = fixed(402)
        // 固定账单（27 / 28 / 35 / 38 / 49 / 50）
        static let billRent = fixed(501)
        static let billNetflix = fixed(502)
        static let billElectricity = fixed(503)
        static let billSpotify = fixed(504)
        static let incomeSalaryTemplate = fixed(505)
        // 保修柜（67 / 68）
        static let warrantyBosch = fixed(601)
        static let warrantyDyson = fixed(602)
        static let warrantyKeyboard = fixed(603)
        static let warrantySony = fixed(604)
        static let warrantyRiceCooker = fixed(605)
        static let warrantyDell = fixed(606)
        static let warrantyOldPhone = fixed(607)
        static let warrantyOldHeadphones = fixed(608)
        // 月结单（10 / 11）
        static let statementOct = fixed(701)
        static let statementSep = fixed(702)
        static let statementAug = fixed(703)
        // 告示（09）
        static let taskCloseAllWeek = fixed(801)
        static let taskNotes = fixed(802)
        static let taskAI = fixed(803)
        // 电力（02，变体 seedPowerPlan）
        static let powerPlanNov = fixed(901)

        static func fixed(_ n: Int) -> UUID {
            UUID(uuidString: String(format: "F1C70000-0000-4000-8000-%012d", n))!
        }
    }

    // MARK: - 调试口子（题 342 / 550：长街名的版式）

    /// 启动参数 `-STDebugStreetCurrency <三字母码>`（只在 DEBUG 构建 + 夹具模式下认；Release 恒 nil）：把夹具里那条日元街（25 屏）换成指定币种，
    /// 拍币种胶囊那一排和 A29-8 牌子上的长街名（STN / BAM / VEF / MGA、SGD / CAD / AUD）。不存盘、只换币种码，金额照旧。
    static var debugStreetCurrency: String? {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        guard V7LaunchOptions.isMockupFixture, let i = args.lastIndex(of: "-STDebugStreetCurrency"), args.indices.contains(i + 1) else { return nil }
        let code = args[i + 1].trimmingCharacters(in: .whitespaces).uppercased()
        return code.count == 3 && code.allSatisfy({ $0.isLetter }) ? code : nil
        #else
        return nil
        #endif
    }

    // MARK: - 入口

    /// 契约入口：按 `defaultLang` 种。
    static func seed(into context: ModelContext) throws {
        try seed(into: context, lang: defaultLang)
    }

    /// 幂等：先清空 13 张表再种。`lang` 决定商家名 / 备注用中文稿还是英文稿。
    static func seed(into context: ModelContext, lang: String) throws {
        try clearAll(context)
        let builder = MockupBuilder(context: context, zh: lang.hasPrefix("zh"))
        MockupLongSum.reset()
        builder.build()
        try MockupLongSum.scaleAll(context)
        try context.save()
    }

    /// `StreetSettings` 置成稿图状态：结账日 1 号、主币种 GBP、开关全开、SINCE 08.01。
    static func apply(settings: Void = ()) {
        StreetSettings.billingDay = 1
        StreetSettings.homeCurrency = currency
        StreetSettings.closeReminderOn = true
        StreetSettings.boardWeeklyRefreshOn = true
        StreetSettings.locationOnReceipts = true
        StreetSettings.lateEntryStamps = true
        StreetSettings.firstOpenAt = firstOpenAt
        StreetSettings.onboardingCompletedAt = date(2026, 8, 1, 10, 5)
        StreetSettings.legacyPurgedAt = date(2026, 8, 1, 10, 0)
        StreetSettings.lastBillsRunAt = now
        StreetSettings.lastBoardWeekKey = StreetClock.weekKey(now)
        StreetSettings.lastStatementPeriodKey = "2026-10"
    }

    // MARK: - 变体（屏幕组的 prepare 调）

    /// 02 规划派：本月电力 £1,200（主币种，11 月这一期）。重复调用不会多出一行。
    static func seedPowerPlan(context: ModelContext) throws {
        let key = periodKey(2026, 11)
        let existing = (try? context.fetch(FetchDescriptor<PowerPlan>())) ?? []
        for plan in existing where plan.periodKey == key { context.delete(plan) }
        context.insert(PowerPlan(id: IDs.powerPlanNov, periodKey: key, currencyCode: currency,
                                 amount: 1200, setAt: date(2026, 11, 1, 8, 30), setBy: PowerPlan.setByMe))
        try MockupLongSum.scaleAll(context)
        try context.save()
    }

    /// 契约里的名字（§1.4「02 屏变体用 MockupFixture.powerOn()」）：同 `seedPowerPlan`。
    static func powerOn(context: ModelContext) throws {
        try seedPowerPlan(context: context)
    }

    /// 契约里的无参写法：用共享容器的 mainContext。
    @MainActor
    static func powerOn() throws {
        try seedPowerPlan(context: SharedModelContainer.shared.container.mainContext)
    }

    /// 03 / 04 / 08 / 13 / 15 / 26 / 52：掌柜带路记了「星巴克 32」之后（今天 4 张 £81.50、5 个章）。
    /// 14:03 那张 + 一个章 + 写了一句的章 + 一条回执。重复调用不会多出一张。
    static func seedAfterKeeperEntry(context: ModelContext, lang: String = MockupFixture.defaultLang) throws {
        let zh = lang.hasPrefix("zh")
        let all = (try? context.fetch(FetchDescriptor<Transaction>())) ?? []
        guard !all.contains(where: { $0.id == IDs.afterStarbucks }) else { return }
        let at = date(2026, 11, 24, 14, 3)
        let tx = Transaction(amount: 32.00, currencyCode: currency,
                             merchant: zh ? "星巴克" : "Starbucks", date: at, category: "Coffee",
                             latitude: 51.51855, longitude: -0.1238,
                             locationName: zh ? "星巴克 · Holborn" : "Starbucks · Holborn",
                             cardName: "Visa 4821", createdAt: at,
                             note: zh ? "下午和同事" : "afternoon with colleagues",
                             source: ReceiptSource.keeper)
        tx.id = IDs.afterStarbucks
        context.insert(tx)
        let stamp = Award(kind: .stamp, earnedAt: at, sourceID: tx.id)
        let noteStamp = Award(kind: .noteStamp, earnedAt: at, sourceID: tx.id)
        context.insert(stamp)
        context.insert(noteStamp)
        let undo = UndoPlan(.deleteTransaction(id: tx.id), .revokeAwards([stamp.id, noteStamp.id]))
        let record = ChangeRecord(at: at, actor: ChangeActor.keeper.rawValue, kind: ChangeKind.addReceipt.rawValue,
                                  titleZh: "记了 星巴克 £32.00", titleEn: "Logged Starbucks £32.00",
                                  detailZh: "咖啡铺 · 掌柜带路「星巴克 32」",
                                  detailEn: "Coffee shop · Keeper, from \"Starbucks 32\"",
                                  payload: try? JSONEncoder().encode(undo),
                                  entityIDs: [tx.id], awardIDs: [stamp.id, noteStamp.id], undoable: true)
        context.insert(record)
        try MockupLongSum.scaleAll(context)
        try context.save()
    }

    /// 49 / 50：「先问我」的电费今天到日子（基础数据集里这一期已跳过、下一张 12.24 —— 27 屏的样子）。
    static func makeBillDue(context: ModelContext) throws {
        let templates = (try? context.fetch(FetchDescriptor<RecurringTemplate>())) ?? []
        guard let bill = templates.first(where: { $0.id == IDs.billElectricity }) else { return }
        bill.nextDueDate = date(2026, 11, 24, 9, 0)
        bill.skippedPeriodKey = nil
        try context.save()
    }

    /// 62 / 63：结账日改成 20 号。设置写 20、换上 20 号起算的月结单（10.20 期 / 9.20 期照 63 屏，其余按小票算）
    /// 与本期电力 £1,200（「本期剩」= 1,200 − 本期小票）。
    static func applyBillingDay20(context: ModelContext) throws {
        StreetSettings.billingDay = 20
        let builder = MockupBuilder(context: context, zh: defaultLang.hasPrefix("zh"))
        try builder.replaceStatementsWithBillingDay20()
        try MockupLongSum.scaleAll(context)
        try context.save()
    }

    // MARK: - 清空

    /// 13 张表全部清空（逐行删：内存库不支持批量删除请求）。
    static func clearAll(_ context: ModelContext) throws {
        func wipe<T: PersistentModel>(_ type: T.Type) throws {
            for row in try context.fetch(FetchDescriptor<T>()) { context.delete(row) }
        }
        try wipe(ChangeRecord.self)
        try wipe(Award.self)
        try wipe(DayClose.self)
        try wipe(MonthStatement.self)
        try wipe(PowerPlan.self)
        try wipe(BulletinTask.self)
        try wipe(StreetItemState.self)
        try wipe(VaultGoal.self)
        try wipe(WarrantyItem.self)
        try wipe(Transaction.self)
        try wipe(CategoryRule.self)
        try wipe(RecurringTemplate.self)
        try wipe(TransactionCategory.self)
        try context.save()
    }

    // MARK: - 小工具

    /// 本地日历上的一个时刻。
    static func date(_ y: Int, _ m: Int, _ d: Int, _ hour: Int = 12, _ minute: Int = 0) -> Date {
        var comps = DateComponents()
        comps.year = y; comps.month = m; comps.day = d; comps.hour = hour; comps.minute = minute
        return StreetClock.calendar.date(from: comps)!
    }

    /// 自然月的账期键（结账日 1 号时 `PeriodEngine.key(for:)` 的格式）："2026-10"。
    static func periodKey(_ y: Int, _ m: Int) -> String { String(format: "%04d-%02d", y, m) }
}
