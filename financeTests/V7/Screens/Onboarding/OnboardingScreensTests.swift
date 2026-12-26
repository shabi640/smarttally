//
//  OnboardingScreensTests.swift
//  financeTests · v7 屏幕组 U11（新手引导 53 / 54 / 55 / 56）
//
//  简报「单测」：步骤状态机（跳过 / 下一步 / 记账触发进第 3 步 / 完成写设置）；币种默认值。
//  另加：54 的气泡跟着壳摆 / 收；55 今天块与示例日结单的字（第一天记了星巴克 £4.60 → 稿 55 那几行，中英）；
//  56 预览条（没设 = 稿里的示例、设了 = 真的）；22:00 开关写设置 + 要权限；导入备份的两条判定；文案逐字。
//  全局状态（StreetClock / StreetSettings / StreetEvents / 要权限的口子）钉死后复原；套件挂 `.v7Serial`（进程级的门）。
//  ⛔ 这里绝不调真的 `requestAuthorization`（共享模拟器上会弹系统框挡住别人的截图）：`OnboardingProgress.requestNotifications` 一律换成假的。
//

import Testing
import Foundation
import SwiftData
@testable import finance

// MARK: - 世界

@MainActor
final class OnboardingWorld {
    let container: ModelContainer
    let ctx: ModelContext
    /// 假的「要通知权限」被叫了几次。
    private(set) var permissionAsks = 0

    private let savedNow: () -> Date
    private let savedBillingDay: Int
    private let savedHome: String
    private let savedFirstOpen: Date?
    private let savedCompleted: Date?
    private let savedReminder: Bool
    private let savedRequester: @MainActor () async -> Bool

    /// 稿图 54–56 那一天：2026-11-01（周日）09:41。
    static var day1: Date { MockupFixture.date(2026, 11, 1, 9, 41) }

    /// - Parameter shops: 种九家默认店（`false` = 一张空库，测「新装的 App」）。
    init(shops: Bool = true, firstOpen: Bool = true) throws {
        container = try SharedModelContainer.makeInMemoryContainer()
        ctx = ModelContext(container)
        savedNow = StreetClock.now
        savedBillingDay = StreetSettings.billingDay
        savedHome = StreetSettings.homeCurrency
        savedFirstOpen = StreetSettings.firstOpenAt
        savedCompleted = StreetSettings.onboardingCompletedAt
        savedReminder = StreetSettings.closeReminderOn
        savedRequester = OnboardingProgress.requestNotifications
        let pinned = Self.day1
        StreetClock.now = { pinned }
        StreetSettings.billingDay = 1
        StreetSettings.homeCurrency = "GBP"
        StreetSettings.firstOpenAt = firstOpen ? MockupFixture.date(2026, 11, 1, 9, 0) : nil
        StreetSettings.onboardingCompletedAt = nil
        StreetSettings.closeReminderOn = true
        StreetEvents.reset()
        StreetEvents.on { event, context in StampEngine.handle(event, context: context) }
        OnboardingProgress.requestNotifications = { [unowned self] in
            self.permissionAsks += 1
            return true
        }
        if shops { try ShopsEngine.seedIfEmpty(context: ctx) }
    }

    func tearDown() {
        StreetClock.now = savedNow
        StreetSettings.billingDay = savedBillingDay
        StreetSettings.homeCurrency = savedHome
        StreetSettings.firstOpenAt = savedFirstOpen
        StreetSettings.onboardingCompletedAt = savedCompleted
        StreetSettings.closeReminderOn = savedReminder
        OnboardingProgress.requestNotifications = savedRequester
        StreetEvents.reset()
    }

    func shop(_ key: String) throws -> TransactionCategory {
        try #require(ShopsEngine.allShops(context: ctx).first { $0.systemKey == key })
    }

    /// 在咖啡铺手记一张（同用户点招牌、填数、付款：走 U2 的 `ReceiptWriter.pay`，事件照发）。
    @discardableResult
    func payCoffee(_ amount: Double, merchant: String = "星巴克") throws -> UUID {
        let coffee = try shop("coffee")
        let draft = ReceiptDraft(shopID: coffee.shopID, merchant: merchant, amount: amount, currencyCode: "GBP",
                                 date: StreetClock.now(), source: ReceiptSource.manual)
        return try ReceiptWriter.pay(draft, shop: coffee, learn: false, context: ctx).receiptID
    }

    var categoryCount: Int { (try? ctx.fetchCount(FetchDescriptor<TransactionCategory>())) ?? 0 }
}

@Suite(.v7Serial)
@MainActor
struct OnboardingScreensTests {

    // MARK: - 状态机：跳过 / 下一步 / 完成写设置

    @Test func skipFinishesFromEveryStep() throws {
        for step in OnboardingStep.allCases {
            let w = try OnboardingWorld(shops: false, firstOpen: false)
            defer { w.tearDown() }
            let router = AppRouter(onboarding: step)
            router.keeperText = OnboardingCopy.sayExample()
            OnboardingProgress.finish(router: router, context: w.ctx)
            #expect(router.onboarding == nil)
            #expect(StreetSettings.onboardingCompletedAt == OnboardingWorld.day1)
            #expect(StreetSettings.firstOpenAt == OnboardingWorld.day1)
            #expect(w.categoryCount == DefaultShops.all.count)     // 新装的 App：跳过也有一条九家店的街
            #expect(router.keeperText.isEmpty)                      // 第 2 步替你打的例句收回
        }
    }

    @Test func finishDoesNotOverwriteEarlierDates() throws {
        let w = try OnboardingWorld()
        defer { w.tearDown() }
        let earlier = MockupFixture.date(2026, 8, 1, 10, 0)
        StreetSettings.onboardingCompletedAt = earlier          // 「再看一遍」的人
        let router = AppRouter(onboarding: .power)
        router.keeperText = "Tesco 38"                           // 用户自己打的字不动
        OnboardingProgress.next(router: router, context: w.ctx)  // 最后一步的「下一步」= 完成
        #expect(router.onboarding == nil)
        #expect(StreetSettings.onboardingCompletedAt == earlier)
        #expect(StreetSettings.firstOpenAt == MockupFixture.date(2026, 11, 1, 9, 0))
        #expect(router.keeperText == "Tesco 38")
    }

    @Test func nextWalksTheFourSteps() throws {
        let w = try OnboardingWorld(shops: false, firstOpen: false)
        defer { w.tearDown() }
        let router = AppRouter(onboarding: .start)
        OnboardingProgress.openStreet(currency: "eur", router: router, context: w.ctx)
        #expect(router.onboarding == .say)
        #expect(StreetSettings.homeCurrency == "EUR")
        #expect(StreetSettings.firstOpenAt == OnboardingWorld.day1)      // SINCE = 按「开街」那一刻
        #expect(w.categoryCount == DefaultShops.all.count)
        #expect(StreetSettings.onboardingCompletedAt == nil)              // 还没走完
        OnboardingProgress.next(router: router, context: w.ctx)
        #expect(router.onboarding == .close)
        OnboardingProgress.next(router: router, context: w.ctx)
        #expect(router.onboarding == .power)
        OnboardingProgress.next(router: router, context: w.ctx)
        #expect(router.onboarding == nil)
        #expect(StreetSettings.onboardingCompletedAt == OnboardingWorld.day1)
    }

    @Test func openStreetKeepsTheCurrencyWhenUnchanged() throws {
        let w = try OnboardingWorld()
        defer { w.tearDown() }
        var changed: [String] = []
        StreetEvents.on { event, _ in if case .settingsChanged(let key) = event { changed.append(key) } }
        let router = AppRouter(onboarding: .start)
        OnboardingProgress.openStreet(currency: "GBP", router: router, context: w.ctx)
        #expect(changed.isEmpty)
        #expect(StreetSettings.firstOpenAt == MockupFixture.date(2026, 11, 1, 9, 0))   // 已有的 SINCE 不改
        let again = AppRouter(onboarding: .start)
        OnboardingProgress.openStreet(currency: "USD", router: again, context: w.ctx)
        #expect(changed == ["homeCurrency"])
        #expect(StreetSettings.homeCurrency == "USD")
    }

    // MARK: - 记账触发进第 3 步

    @Test func receiptRules() {
        #expect(OnboardingRules.advancesOnReceipt(step: .say, source: ReceiptSource.manual))
        #expect(OnboardingRules.advancesOnReceipt(step: .say, source: ReceiptSource.keeper))
        #expect(OnboardingRules.advancesOnReceipt(step: .say, source: ReceiptSource.shortcut))
        #expect(OnboardingRules.advancesOnReceipt(step: .say, source: nil))
        #expect(!OnboardingRules.advancesOnReceipt(step: .say, source: ReceiptSource.bill))
        #expect(!OnboardingRules.advancesOnReceipt(step: .say, source: ReceiptSource.autoSave))
        #expect(!OnboardingRules.advancesOnReceipt(step: .say, source: ReceiptSource.settlement))
        for step in [OnboardingStep.start, .close, .power] {
            #expect(!OnboardingRules.advancesOnReceipt(step: step, source: ReceiptSource.manual))
        }
        #expect(!OnboardingRules.advancesOnReceipt(step: nil, source: ReceiptSource.manual))
    }

    @Test func payingInStepTwoMovesToStepThree() throws {
        let w = try OnboardingWorld()
        defer { w.tearDown() }
        let router = AppRouter(onboarding: .say)
        OnboardingProgress.attach(router: router, context: w.ctx)
        try w.payCoffee(4.6)
        #expect(router.onboarding == .close)
        try w.payCoffee(3.2, merchant: "Pret")          // 第二张不再往前推
        #expect(router.onboarding == .close)
    }

    @Test func automaticReceiptsDoNotMoveTheGuide() throws {
        let w = try OnboardingWorld()
        defer { w.tearDown() }
        let router = AppRouter(onboarding: .say)
        OnboardingProgress.attach(router: router, context: w.ctx)
        let rent = Transaction(amount: 1200, merchant: "Rent", date: StreetClock.now(), category: "Home",
                               source: ReceiptSource.bill)
        OnboardingProgress.handle(.receiptWritten(rent), context: w.ctx)
        #expect(router.onboarding == .say)
        OnboardingProgress.handle(.dayClosed(DayClose(dayKey: "2026-11-01")), context: w.ctx)
        #expect(router.onboarding == .say)
        let mine = Transaction(amount: 4.6, merchant: "星巴克", date: StreetClock.now(), category: "Coffee",
                               source: ReceiptSource.keeper)
        OnboardingProgress.handle(.receiptWritten(mine), context: w.ctx)
        #expect(router.onboarding == .close)
    }

    @Test func attachSeedsAnEmptyBookOnce() throws {
        let w = try OnboardingWorld(shops: false)
        defer { w.tearDown() }
        #expect(w.categoryCount == 0)
        let router = AppRouter(onboarding: .start)
        OnboardingProgress.attach(router: router, context: w.ctx)
        OnboardingProgress.attach(router: router, context: w.ctx)
        #expect(w.categoryCount == DefaultShops.all.count)
        #expect(OnboardingProgress.router === router)
    }

    // MARK: - 54 的气泡跟着壳

    @Test func coachFollowsTheShell() {
        typealias S = OnboardingRules.CoachState
        let coach = STOverlay.coach(.say)
        #expect(OnboardingRules.coachAction(S(step: .say)) == .show(.say))
        #expect(OnboardingRules.coachAction(S(step: .say, overlay: coach)) == .none)
        #expect(OnboardingRules.coachAction(S(step: .say, streetDepth: 1, overlay: coach)) == .hide)      // 推进店页
        #expect(OnboardingRules.coachAction(S(step: .say, streetDepth: 1)) == .none)
        #expect(OnboardingRules.coachAction(S(step: .say, sheetOpen: true)) == .none)                    // 弹层开着不摆
        #expect(OnboardingRules.coachAction(S(step: .say, sheetOpen: true, overlay: coach)) == .hide)
        #expect(OnboardingRules.coachAction(S(step: .say, channel: .board, overlay: coach)) == .hide)    // 换频道
        #expect(OnboardingRules.coachAction(S(step: .say, channel: .board)) == .none)
        #expect(OnboardingRules.coachAction(S(step: .say, overlay: .printed(receiptID: UUID()))) == .none) // 08 盖着不抢
        #expect(OnboardingRules.coachAction(S(step: .close, overlay: coach)) == .hide)                   // 进了第 3 步
        #expect(OnboardingRules.coachAction(S(step: .close)) == .none)
        #expect(OnboardingRules.coachAction(S(step: .close, overlay: .dayClosed(dayKey: "2026-11-01"))) == .none)
        #expect(OnboardingRules.coachAction(S(step: nil, overlay: coach)) == .hide)
        #expect(OnboardingRules.coachAction(S(step: .say, overlay: .coach(.close))) == .show(.say))
    }

    @Test func coachStateReadsTheRouter() {
        let router = AppRouter(onboarding: .say)
        #expect(OnboardingRules.CoachState(router: router) == OnboardingRules.CoachState(step: .say))
        router.push(.shopPay(shopID: nil, draft: nil))
        #expect(OnboardingRules.CoachState(router: router).streetDepth == 1)
        router.popToRoot()
        router.show(.coach(.say))
        #expect(OnboardingRules.CoachState(router: router).overlay == .coach(.say))
        router.present(.power)
        let s = OnboardingRules.CoachState(router: router)
        #expect(s.sheetOpen && s.overlay == nil)
    }

    @Test func stepTwoTypesTheExampleAndTakesItBack() {
        let router = AppRouter(onboarding: .say)
        OnboardingProgress.enter(.say, router: router)
        #expect(router.keeperText == OnboardingCopy.sayExample())
        let container = try? SharedModelContainer.makeInMemoryContainer()
        guard let container else { Issue.record("内存库建不出来"); return }
        let ctx = ModelContext(container)
        OnboardingProgress.leave(.say, to: .close, router: router, context: ctx)
        #expect(router.keeperText.isEmpty)
        router.keeperText = "Tesco 38"
        OnboardingProgress.enter(.say, router: router)          // 条里有字不动
        #expect(router.keeperText == "Tesco 38")
        OnboardingProgress.leave(.say, to: .close, router: router, context: ctx)
        #expect(router.keeperText == "Tesco 38")
    }

    // MARK: - 22:00 收摊提醒

    @Test func reminderSwitchWritesAndAsksForPermission() async throws {
        let w = try OnboardingWorld()
        defer { w.tearDown() }
        var changed: [String] = []
        StreetEvents.on { event, _ in if case .settingsChanged(let key) = event { changed.append(key) } }
        await OnboardingProgress.setReminder(true, context: w.ctx)        // 本来就开着：什么都不做
        #expect(w.permissionAsks == 0)
        #expect(changed.isEmpty)
        await OnboardingProgress.setReminder(false, context: w.ctx)
        #expect(!StreetSettings.closeReminderOn)
        #expect(w.permissionAsks == 0)
        #expect(changed == [StreetSettings.Key.closeReminderOn])
        await OnboardingProgress.setReminder(true, context: w.ctx)
        #expect(StreetSettings.closeReminderOn)
        #expect(w.permissionAsks == 1)
        // 写设置一次 + 给了权限后让 E7 重排一次
        #expect(changed == [StreetSettings.Key.closeReminderOn, StreetSettings.Key.closeReminderOn,
                            StreetSettings.Key.closeReminderOn])
    }

    @Test func leavingStepThreeAsksOnlyWithTheSwitchOn() {
        #expect(OnboardingRules.asksNotifications(leaving: .close, to: .power, reminderOn: true))
        #expect(!OnboardingRules.asksNotifications(leaving: .close, to: .power, reminderOn: false))
        #expect(!OnboardingRules.asksNotifications(leaving: .say, to: .close, reminderOn: true))
        #expect(!OnboardingRules.asksNotifications(leaving: .start, to: .say, reminderOn: true))
    }

    // MARK: - 53 币种默认值

    @Test func currencyDefaultIsTheHomeCurrency() throws {
        let w = try OnboardingWorld()
        defer { w.tearDown() }
        let gbp = OnboardingCurrencyChoice.initial()
        #expect(gbp.selected == "GBP")
        #expect(gbp.items(lang: "zh-Hans").map(\.title) == ["£ GBP · 英镑", "€ EUR", "$ USD", "¥ CNY", "¥ JPY", "HK$", "更多"])
        #expect(gbp.items(lang: "en").map(\.title) == ["£ GBP · Pound", "€ EUR", "$ USD", "¥ CNY", "¥ JPY", "HK$", "more"])
        #expect(gbp.items().map(\.id) == ["GBP", "EUR", "USD", "CNY", "JPY", "HKD", OnboardingCurrencyChoice.moreID])
        StreetSettings.homeCurrency = "JPY"
        let jpy = OnboardingCurrencyChoice.initial()
        #expect(jpy.selected == "JPY")
        #expect(jpy.items(lang: "zh-Hans").map(\.title) == ["£ GBP", "€ EUR", "$ USD", "¥ CNY", "¥ JPY · 日元", "HK$", "更多"])
        // 表外的币种（「更多」里选的）排到最前
        let sek = OnboardingCurrencyChoice(selected: "sek")
        #expect(sek.codes == ["SEK", "GBP", "EUR", "USD", "CNY", "JPY", "HKD"])
        #expect(sek.items(lang: "en").first?.title.hasPrefix("SEK · ") == true)
        #expect(OnboardingCopy.openButton("GBP", lang: "zh-Hans") == "开街 · 英镑街")
        #expect(OnboardingCopy.openButton("GBP", lang: "en") == "Open · £ street")
        #expect(OnboardingCopy.openButton("EUR", lang: "zh-Hans") == "开街 · 欧元街")
        #expect(OnboardingCopy.openButton("HKD", lang: "en") == "Open · HK$ street")
    }

    @Test func currencySheetListsAndSearches() {
        let all = OnboardingCurrencyChoice.allCodes()
        #expect(Array(all.prefix(6)) == OnboardingCurrencyChoice.common)
        #expect(Set(all).count == all.count)
        #expect(all.allSatisfy { DraftAudit.isKnownCurrencyCode($0) })
        #expect(OnboardingCurrencyChoice.search("", in: all) == all)
        #expect(OnboardingCurrencyChoice.search("jp", in: all) == ["JPY"])
        #expect(OnboardingCurrencyChoice.search("日元", in: all) == ["JPY"])
        #expect(OnboardingCurrencyChoice.search("pound", in: all).first == "GBP")
    }

    // MARK: - 54 / 55 / 56 的字与数

    @Test func sayStepIsTheRealFirstDayStreet() throws {
        let w = try OnboardingWorld()
        defer { w.tearDown() }
        let m = OnboardingSayModel.load(context: w.ctx, lang: "zh-Hans")
        #expect(m.today.big == "£0")
        #expect(m.today.placeholder)
        #expect(m.today.n == "还没有小票")
        #expect(m.today.stampsLine == "0 个章")
        #expect(m.today.tag == .notOpenYet)
        #expect(m.today.capL == STStripPart("记一张小票，那家店的灯就亮"))
        #expect(m.today.capR == STStripPart("不用设任何东西"))
        #expect(m.today.button == nil)
        #expect(m.shops.first?.name == "咖啡")
        #expect(m.shops.count >= 8)
        #expect(m.decorations.plaque == ["SINCE 11.01 · 第 1 天", "0 张 · 0 封", "东西 0 / 32"])
        let en = OnboardingSayModel.load(context: w.ctx, lang: "en")
        #expect(en.today.capL == STStripPart("Log a receipt and that shop lights up"))
        #expect(en.today.capR == STStripPart("nothing to set up"))
    }

    @Test func closeStepAfterTheFirstReceipt() throws {
        let w = try OnboardingWorld()
        defer { w.tearDown() }
        try w.payCoffee(4.6)
        let m = OnboardingCloseModel.load(context: w.ctx, lang: "zh-Hans")
        #expect(m.todayKey == "2026-11-01")
        #expect(m.today == OnboardingCloseModel.Today(big: "£4.60", placeholder: false, n: "1 张小票", stampsLine: "1 个章",
                                                      stamps: 1, tag: .open, capL: "第一张 · 咖啡铺亮了",
                                                      capR: "22:00–24:00 这儿多一个大钮", button: "收摊 · 打日结单"))
        #expect(m.sample.head == "DAILY CLOSE · 11.01 SUN")
        #expect(m.sample.headR == "No.D-0001")
        #expect(m.sample.lines == [.init(k: "小票", v: "1 张 · £4.60"), .init(k: "去了", v: "咖啡"),
                                   .init(k: "写了一句的", v: "0 张"), .init(k: "补记的", v: "0 张")])
        #expect(m.sample.totalLabel == "SEALED")
        #expect(m.sample.totalValue == "£4.60")
        #expect(m.sample.stamp == "已 封")
        #expect(m.sample.metaL == "第 1 封 · SAMPLE")
        #expect(m.sample.metaR == "明天 22:00 再来")
        #expect(m.sample.isSample)
        #expect(m.reminderOn)

        let en = OnboardingCloseModel.load(context: w.ctx, lang: "en")
        #expect(en.today.n == "1 receipt")
        #expect(en.today.stampsLine == "1 stamp")
        #expect(en.today.capL == "First receipt · Coffee lit up")
        #expect(en.today.capR == "22:00–24:00: a big button shows here")
        #expect(en.today.button == "Close up · print day close")
        #expect(en.sample.lines == [.init(k: "Receipts", v: "1 · £4.60"), .init(k: "Went to", v: "Coffee"),
                                    .init(k: "With a note", v: "0 receipts"), .init(k: "Logged late", v: "0 receipts")])
        #expect(en.sample.stamp == "SEALED")
        #expect(en.sample.metaL == "Seal no. 1 · SAMPLE")
        #expect(en.sample.metaR == "See you tomorrow at 22:00")

        // 引导里允许白天收：收了以后大钮没了、标「已收摊」、日结单是真的那张（不再标 SAMPLE），单号不变
        let router = AppRouter(onboarding: .close)
        let outcome = StreetActions.closeDay(dayKey: m.todayKey, router: router, context: w.ctx, feedback: false)
        #expect(outcome == .closed(dayKey: "2026-11-01"))
        #expect(router.overlay == .dayClosed(dayKey: "2026-11-01"))
        let after = OnboardingCloseModel.load(context: w.ctx, lang: "zh-Hans")
        #expect(after.today.button == nil)
        #expect(after.today.tag == .closed)
        #expect(!after.sample.isSample)
        #expect(after.sample.metaL == "第 1 封")
        #expect(after.sample.headR == "No.D-0001")
    }

    @Test func closeStepWithoutAReceipt() throws {
        let w = try OnboardingWorld()
        defer { w.tearDown() }
        let m = OnboardingCloseModel.load(context: w.ctx, lang: "zh-Hans")
        #expect(m.today.big == "£0")
        #expect(m.today.placeholder)
        #expect(m.today.n == "还没有小票")
        #expect(m.today.tag == .notOpenYet)
        #expect(m.today.capL == "记一张小票，那家店的灯就亮")
        #expect(m.today.button == "收摊 · 打日结单")                     // 没花钱也收摊
        #expect(m.sample.lines == [.init(k: "小票", v: "0 张 · £0"), .init(k: "写了一句的", v: "0 张"),
                                   .init(k: "补记的", v: "0 张")])
        #expect(m.sample.totalValue == "£0")
        try w.payCoffee(4.6)
        try w.payCoffee(32, merchant: "Pret")
        let two = OnboardingCloseModel.load(context: w.ctx, lang: "zh-Hans")
        #expect(two.today.capL == "刚记的 · 咖啡铺亮了")
        #expect(two.today.n == "2 张小票")
    }

    @Test func powerPreviewIsTheSampleUntilPowerIsSet() throws {
        let w = try OnboardingWorld()
        defer { w.tearDown() }
        let sample = OnboardingPowerModel.load(context: w.ctx, lang: "zh-Hans")
        #expect(sample == OnboardingPowerModel(powerSet: false, on: 20, pace: "刚通电", state: .normal,
                                               capL: STStripPart("剩 £1,200 / 1,200", bold: ["£1,200"]),
                                               capR: STStripPart("还有 30 天 · 每天还能 £40", bold: ["£40"])))
        let sampleEN = OnboardingPowerModel.load(context: w.ctx, lang: "en")
        #expect(sampleEN.pace == "Just on")
        #expect(sampleEN.capL.text == "Left £1,200 / 1,200")
        #expect(sampleEN.capR.text == "30 days to go · per day £40")
        _ = try PowerEngine.set(amount: 1200, by: PowerPlan.setByMe, context: w.ctx)
        let real = OnboardingPowerModel.load(context: w.ctx, lang: "zh-Hans")
        #expect(real.powerSet)
        #expect(real.pace == "节奏稳")
        #expect(real.on == 20)
        #expect(real.capL.text == "剩 £1,200 / 1,200")
        #expect(real.capR.text == "还有 29 天 · 每天还能 £41")      // E2：还有几天 = 今天之后（11.01 → 29）
    }

    // MARK: - 导入备份

    @Test func importAsksBeforeReplacingABook() {
        #expect(!OnboardingImport.needsConfirm(phoneReceipts: 0))
        #expect(OnboardingImport.needsConfirm(phoneReceipts: 1))
        #expect(OnboardingImport.failure(ImportEngine.Failure.corrupted) == .corrupted)
        #expect(OnboardingImport.failure(CocoaError(.fileReadNoPermission)) == .saveFailed)
        let zh = OnboardingCopy.importReplace(phoneReceipts: 3, backupReceipts: 527, backupShops: 10, lang: "zh-Hans")
        #expect(zh.sub == "手机上现在有 3 张小票；导入后换成备份里的 527 张小票、10 家店。换了就回不去。")
        #expect(zh.replace == "换掉")
        let en = OnboardingCopy.importReplace(phoneReceipts: 1, backupReceipts: 527, backupShops: 10, lang: "en")
        #expect(en.sub == "This phone has 1 receipt now. Importing replaces them with the backup's 527 receipts and 10 shops. This can't be undone.")
    }

    /// 题 200（同 183-A）：「换掉」确认那一句的三个数带千分位，英文单复数；引导 G7 和设置 › 从备份恢复共用这一句。
    @Test func importReplaceGroupsItsNumbers() {
        let zh = OnboardingCopy.importReplace(phoneReceipts: 1060, backupReceipts: 1315, backupShops: 1200, lang: "zh-Hans")
        #expect(zh.sub == "手机上现在有 1,060 张小票；导入后换成备份里的 1,315 张小票、1,200 家店。换了就回不去。")
        let en = OnboardingCopy.importReplace(phoneReceipts: 1060, backupReceipts: 1315, backupShops: 1200, lang: "en")
        #expect(en.sub == "This phone has 1,060 receipts now. Importing replaces them with the backup's 1,315 receipts and 1,200 shops. This can't be undone.")
        let one = OnboardingCopy.importReplace(phoneReceipts: 1, backupReceipts: 1, backupShops: 1, lang: "en")
        #expect(one.sub == "This phone has 1 receipt now. Importing replaces them with the backup's 1 receipt and 1 shop. This can't be undone.")
    }

    @Test func restoringABackupFinishesTheGuide() throws {
        let source = try OnboardingWorld()
        try source.payCoffee(4.6)
        let data = try ExportEngine.backupJSON(context: source.ctx)
        source.tearDown()

        let w = try OnboardingWorld(shops: false, firstOpen: false)
        defer { w.tearDown() }
        let router = AppRouter(onboarding: .start)
        let counts = try ImportEngine.importBackup(data, context: w.ctx)
        OnboardingProgress.finish(router: router, context: w.ctx)
        #expect(counts.transactions == 1)
        #expect(router.onboarding == nil)
        #expect(StreetSettings.onboardingCompletedAt == OnboardingWorld.day1)
        #expect(StreetSettings.firstOpenAt == MockupFixture.date(2026, 11, 1, 9, 0))   // 备份里的 SINCE
        #expect(w.categoryCount == DefaultShops.all.count)
    }

    // MARK: - 文案逐字（稿 + 词典）

    @Test func copyMatchesTheMockups() {
        #expect(OnboardingStep.allCases.map { OnboardingCopy.guideTitle($0, lang: "zh-Hans") } == ["开街", "记第一笔", "晚上收摊", "要不要通电"])
        #expect(OnboardingStep.allCases.map { OnboardingCopy.guideTitle($0, lang: "en") }
                == ["Open your street", "First receipt", "Closing up", "Power on?"])
        #expect(OnboardingCopy.startSteps(lang: "zh-Hans").map { $0.sub }
                == ["点招牌，或者跟掌柜说一句「咖啡 32」· +1 章", "22:00 提醒 · 没花钱也收摊 · +1 封",
                    "说一句「这个月电力 1200」"])
        #expect(OnboardingCopy.startSteps(lang: "en").map { $0.title }
                == ["Log = pay in a shop", "Close up at night = day close", "Power on when you want to plan"])
        #expect(OnboardingCopy.startSteps(lang: "en")[0].sub == "Tap a sign, or tell the Keeper \"Coffee 32\" · +1 stamp")
        #expect(OnboardingCopy.startTitle(lang: "zh-Hans").text == "你的钱\n是一条街")
        #expect(OnboardingCopy.startTitle(lang: "en").bold == ["street"])
        #expect(OnboardingCopy.sayBubbleShop(lang: "en").text
                == "Tap a sign to enter the shop and type the amount yourself.")
        #expect(OnboardingCopy.sayBubbleKeeper(lang: "zh-Hans").text
                == "或者在这儿跟掌柜说一句「咖啡 4.6」——店和时间它填，你看一眼就付。")
        #expect(OnboardingCopy.sayExample(lang: "zh-Hans") == "咖啡 4.6")
        #expect(OnboardingCopy.sayExample(lang: "en") == "Coffee 4.6")
        let bubble = OnboardingCopy.closeBubble(lang: "en")
        #expect(bubble.bold == ["22:00", "Close up", "Close up even if you spent nothing"])
        #expect(STRich.runs(bubble.text, bold: bubble.bold).filter(\.bold).map(\.text) == bubble.bold)
        let row = OnboardingCopy.reminderRow(lang: "zh-Hans")
        #expect(row.label == "22:00 收摊提醒")
        #expect(row.small == "每天一条 · 当天收过就不发 · 设置里能改时间")
        #expect(OnboardingCopy.reminderRow(lang: "en").label == "22:00 closing reminder")
        #expect(OnboardingCopy.watchChoice(lang: "en").title == "Just watch · set nothing")
        #expect(OnboardingCopy.powerChoice(lang: "zh-Hans").title == "设本月电力")
        #expect(OnboardingCopy.previewKicker(lang: "en") == "PREVIEW · WHAT THE STREET GETS")
        #expect(OnboardingCopy.finishButton(lang: "zh-Hans") == "开始记 · 进街区")
        #expect(OnboardingCopy.finishButton(lang: "en") == "Start logging · to the street")
        let link = OnboardingCopy.importLink(lang: "en")
        #expect(link.prefix == "New phone? ")
        #expect(link.link == "Import a backup")
        #expect(link.suffix == " · CSV / JSON")
    }

    @Test func mockupScreensCoverTheFourSteps() {
        #expect(MockupScreensU11.screens.map(\.id) == OnboardingStep.allCases.map(\.mockupID))
        #expect(MockupScreensU11.screens.map(\.id) == ["53-ob-start", "54-ob-say", "55-ob-close", "56-ob-power"])
    }
}
