//
//  OnboardingProgress.swift
//  finance · v7 屏幕组 U11（新手引导）—— 步骤状态机：跳过 / 下一步 / 记账触发进第 3 步 / 完成写设置
//
//  步骤本身存在 `AppRouter.onboarding`（壳的，N-NOTES ②）；这里只决定「什么时候往哪走、走的时候顺手做什么」：
//  · 第三轮 S2a（RULINGS F8-34）：走到头 / 跳过先过 `leaveGuide` —— 没订阅的人出订阅页（99），从那儿出来才 `finish`；订着的人照旧直接 `finish`。
//  · 跳过（每步右上）= 直接完成：`finish` —— 默认店兜底种上（`ShopsEngine.seedIfEmpty`）、`firstOpenAt` 没有就记成现在、
//    清掉第 2 步替你打在掌柜条里的例句、`router.finishOnboarding()`（写 `onboardingCompletedAt`，已有不改：「再看一遍」不刷新它）。
//  · 下一步：53「开街」→ 54；55「下一步 / 气泡 / 收摊」→ 56；56「开始记 · 进街区」= 完成。最后一步一律走 `finish`
//    （`router.advanceOnboarding()` 在最后一步自己调 `finishOnboarding`，但不做上面那几件）。
//  · 记账触发：第 2 步时**人记的**一张小票落库（`receiptWritten`）⇒ 进第 3 步。固定账单自动打的、自动存、结算调整不算
//    （维护任务在「再看一遍」的人第 2 步上补打一张房租，不该把他推到第 3 步）。
//  · 22:00 提醒：第 3 步开关打开 ⇒ 写 `closeReminderOn` + `settingsChanged`（E7 重排）+ 要通知权限；开关默认就是开的，
//    所以从第 3 步往前走（下一步 / 气泡 / 收摊）时开关开着也要一次权限 —— 系统只在没问过时弹框，问过了直接回结果。
//    ⛔ 夹具模式（实拍）不要权限：共享模拟器上的系统弹框会挡住后面所有人的截图。
//  监听装一次（`StreetEvents.installOnce`），处理器看的是「现在在走引导的那个路由」（弱引用，引导页出现时登记）。
//

import Foundation
import SwiftData

/// 纯判定（单测直接调）。
enum OnboardingRules {

    /// 不算「你记的第一笔」的来源：固定账单自动打的、发工资后自动存、结算调整（`ReceiptSource`）。
    static let automaticSources: Set<String> = [ReceiptSource.bill, ReceiptSource.autoSave, ReceiptSource.settlement]

    /// 这张小票落库要不要把引导从第 2 步推到第 3 步。
    static func advancesOnReceipt(step: OnboardingStep?, source: String?) -> Bool {
        guard step == .say else { return false }
        guard let source else { return true }       // 1.0 / 夹具写的行没有来源：按人记的算
        return !automaticSources.contains(source)
    }

    /// 54 的气泡（`STOverlay.coach(.say)`）现在该不该摆：第 2 步、在街区频道、街区栈在根页、没有弹层、没有撑满两格、不是一格带条（那两种气泡在页面里）。
    struct CoachState: Equatable {
        var step: OnboardingStep?
        var channel: STChannel
        var streetDepth: Int
        var sheetOpen: Bool
        var overlay: STOverlay?
        /// 撑满两格（Duo 内屏横着，`\.stPane.kind == .span`，稿图 175–178）：手机 54 那两个浮动气泡在这里是左半的两条说明（176），
        /// 不开 `.coach` 覆盖层、开着的收掉（契约 §6.5 末）。路由不知道页面的格，由 `OnboardingFlow` 读环境值后写进来；默认 false = 手机和一格。
        var spanned: Bool = false
        /// 一格带条（Duo 外屏 / 分屏：`stPane.kind` 不是手机、不是撑满、`rail != nil`，见 `sayBubblesInFlow`）：外屏比手机矮，浮动的两个气泡会叠在一起或压住街，
        /// 所以第 2 步的两个气泡改成页面里的内容（跟在街下面，`OnboardingSayPage`），同样不开 `.coach` 覆盖层、开着的收掉（所有者选择题 123，先按建议 A）。
        /// 同 `spanned` 由 `OnboardingFlow` 读环境值后写进来；默认 false = 手机和竖着撑满整块屏（那两种照手机，`rail == nil`）。
        var flowBubbles: Bool = false

        @MainActor init(router: AppRouter) {
            step = router.onboarding
            channel = router.channel
            streetDepth = router.path(for: .street).count
            sheetOpen = router.sheet != nil || router.pendingSheet != nil
            overlay = router.overlay
        }

        init(step: OnboardingStep?, channel: STChannel = .street, streetDepth: Int = 0, sheetOpen: Bool = false,
             overlay: STOverlay? = nil, spanned: Bool = false, flowBubbles: Bool = false) {
            self.step = step; self.channel = channel; self.streetDepth = streetDepth
            self.sheetOpen = sheetOpen; self.overlay = overlay; self.spanned = spanned
            self.flowBubbles = flowBubbles
        }
    }

    enum CoachAction: Equatable {
        case show(OnboardingStep)
        case hide
        case none
    }

    /// 气泡跟着壳的状态走：该摆没摆 → show；摆着但不该摆（推进店页、开弹层、换频道、换了步、撑满两格、一格带条）→ hide；
    /// 别的覆盖层（打出来的小票 08 / 日结单 04）盖着时不抢，等它收起再说 —— 撑满两格 / 一格带条时收掉的也只是 `.coach` 这一种（下面 `default` 一支不动别的覆盖层）。
    static func coachAction(_ s: CoachState) -> CoachAction {
        let wanted: OnboardingStep? = (s.step == .say && s.channel == .street && s.streetDepth == 0 && !s.sheetOpen && !s.spanned && !s.flowBubbles) ? .say : nil
        switch s.overlay {
        case .coach(let shown)?:
            guard let wanted else { return .hide }
            return shown == wanted ? .none : .show(wanted)
        case nil:
            return wanted.map { .show($0) } ?? .none
        default:
            return .none
        }
    }

    /// 第 2 步的两个气泡要不要改成页面里的内容（跟在街下面）：Duo 一格带条 = `kind` 不是手机、不是撑满两格、条在（外屏、分屏；契约 §6.1「`.phone` 只是手机族的默认值」）。
    /// 竖着拿时引导撑满整块屏、`rail == nil`、排得像手机，不在这里（还是浮动的覆盖层气泡）；手机（`kind == .phone`）一直是覆盖层。
    /// `keeperPeek`（`router.onboardingKeeperPeek`，默认 false）：竖着拿、引导里掌柜被请到下格看答案时，引导页缩回上格（不再撑满整块屏，`rail == nil`、`kind == .main`），
    /// 浮动的覆盖层气泡是按整块屏的坐标摆的、会叠到下格去，所以这时两个气泡也改成页面里的内容、跟在街下面（稿图 232，② 不带尖角，`OnboardingSayFlowBubble.showsNib`）。
    /// 手机（`kind == .phone`）、撑满两格（`kind == .span`）不受它影响；横着请来时条还在（`rail != nil`），本来就是页面里的内容。
    static func sayBubblesInFlow(_ pane: STPaneMetrics, keeperPeek: Bool = false) -> Bool {
        pane.kind != .phone && pane.kind != .span && (pane.rail != nil || keeperPeek)
    }

    /// 从第 3 步往前走时要不要要通知权限（开关开着才要）。
    static func asksNotifications(leaving old: OnboardingStep, to new: OnboardingStep, reminderOn: Bool) -> Bool {
        old == .close && new == .power && reminderOn
    }
}

@MainActor
enum OnboardingProgress {

    /// 现在在走引导的那个路由（`OnboardingFlow` 出现时登记；弱引用，不留住它）。
    private(set) static weak var router: AppRouter?

    /// 要通知权限（单测换成假的；真的那个会弹系统框）。
    static var requestNotifications: @MainActor () async -> Bool = { await NotificationEngine.requestAuthorization() }

    static let listenerName = "U11.OnboardingProgress"

    // MARK: - 登记

    /// 引导页出现时调：记下路由、装一次 `receiptWritten` 监听、默认店兜底（第 2 步要一条真的街；新装的 App 店表是空的，
    /// 1.0 的首启屏在 v7 里已经没了，没人种 —— `seedIfEmpty` 只在完全空表时种，幂等）。
    static func attach(router: AppRouter, context: ModelContext) {
        self.router = router
        StreetEvents.installOnce(listenerName) {
            StreetEvents.on { event, context in handle(event, context: context) }
        }
        try? ShopsEngine.seedIfEmpty(context: context)
    }

    /// 事件处理器（`attach` 装的就是它；单测直接调）。
    static func handle(_ event: StreetEvent, context: ModelContext) {
        guard case .receiptWritten(let tx) = event, let router else { return }
        guard OnboardingRules.advancesOnReceipt(step: router.onboarding, source: tx.source) else { return }
        router.advanceOnboarding()
    }

    // MARK: - 进 / 出某一步

    /// 进到某一步时：第 2 步把例句「星巴克 4.6」打进掌柜条（稿 54：条里已经打着，按 → 就问掌柜）；条里有字就不动。
    static func enter(_ step: OnboardingStep, router: AppRouter) {
        if step == .say, router.keeperText.isEmpty {
            router.keeperText = OnboardingCopy.sayExample()
        }
    }

    /// 离开某一步时：离开第 2 步把没动过的例句收回；从第 3 步往前走、开关开着 ⇒ 要一次通知权限。
    static func leave(_ old: OnboardingStep, to new: OnboardingStep, router: AppRouter, context: ModelContext) {
        if old == .say { clearExample(router) }
        if OnboardingRules.asksNotifications(leaving: old, to: new, reminderOn: StreetSettings.closeReminderOn) {
            Task { await askNotifications(context: context) }
        }
    }

    // MARK: - 走

    /// 53「开街 →」：主币种换了就写（`StreetSettings.homeCurrency` 是 1.0 共用的那一格）、默认店兜底、记下开街时刻（SINCE），进第 2 步。
    static func openStreet(currency: String, router: AppRouter, context: ModelContext, now: Date = StreetClock.now()) {
        let code = StreetMoney.normalized(currency)
        if code != StreetMoney.normalized(StreetSettings.homeCurrency) {
            StreetSettings.homeCurrency = code
            StreetEvents.post(.settingsChanged(key: "homeCurrency"), context: context)
        }
        try? ShopsEngine.seedIfEmpty(context: context)
        if StreetSettings.firstOpenAt == nil { StreetSettings.firstOpenAt = now }
        next(router: router, context: context, now: now)
    }

    /// 下一步（最后一步 = 完成）。
    static func next(router: AppRouter, context: ModelContext, now: Date = StreetClock.now()) {
        guard let step = router.onboarding else { return }
        if step.next == nil {
            leaveGuide(router: router, context: context, now: now)
        } else {
            router.advanceOnboarding()
        }
    }

    /// 引导走到头（56 的大钮）或被跳过（每一步右上）—— 第三轮 S2a，RULINGS F8-34、稿图 §3.13 的 53–56 四行；S4 照 F9-54 收窄：
    /// **第一次打开、没订阅** ⇒ 出订阅页（99；在那儿「先不订，进街区」或订上了才算走完，`PaywallRouting.close` 调 `finish`）；
    /// 已经订着、或在设置里「再看一遍」的（`endsAtPaywall` 为假）⇒ 直接完成，同原来。导入备份成功不走这里（直接 `finish`）。
    /// 设置里「再看一遍」开的那一趟（F10-75）：完成之后回设置 —— 走完、每一步的「跳过」、53 导入备份成功都一样（`AppRouter.finishOnboarding`）。
    static func leaveGuide(router: AppRouter, context: ModelContext, center: SubscriptionCenter? = nil,
                           now: Date = StreetClock.now()) {
        guard router.onboarding != nil else { return }
        if endsAtPaywall(center: center) {
            clearExample(router)
            PaywallRouting.open(.onboarding, router: router)
        } else {
            finish(router: router, context: context, now: now)
        }
    }

    /// 53 最底下那一行价钱被点了（稿图 §3.13「价钱那一行 → 99」）：用户自己点的价钱 ⇒ 去订阅页（来路照旧记成引导，
    /// 在那儿「先不订，进街区」或订上了才算走完）。F9-54 管的是走完 / 跳过之后自动出的那一下，这一行不受它管（再看一遍的人点了也去）。
    /// 订着的人那一行本来就不画；真点到了照旧直接完成。
    static func priceLineTapped(router: AppRouter, context: ModelContext, center: SubscriptionCenter? = nil,
                                now: Date = StreetClock.now()) {
        guard router.onboarding != nil else { return }
        if (center ?? .shared).snapshot.cloudEntitled {
            finish(router: router, context: context, now: now)
        } else {
            clearExample(router)
            PaywallRouting.open(.onboarding, router: router)
        }
    }

    /// 这一趟引导走完 / 跳过之后出不出订阅页（RULINGS F9-54）：第一次打开 —— 还没走完过引导（`onboardingCompletedAt == nil`，
    /// 走完 / 跳过 / 导入备份才写，「再看一遍」不刷新它；重装 = App Group 里的设置跟着没了 = 新的第一次）—— 而且没订阅。
    /// 56 的大钮写「下一步 · 掌柜联网」还是「开始记 · 进街区」也看它。
    static func endsAtPaywall(center: SubscriptionCenter? = nil, completedAt: Date? = StreetSettings.onboardingCompletedAt) -> Bool {
        completedAt == nil && !(center ?? .shared).snapshot.cloudEntitled
    }

    /// 56 那颗大钮写什么：第一次打开、没订阅 →「下一步 · 掌柜联网」（F8-34 / F9-54）；设置里「再看一遍」开的那一趟 →「看完了」
    /// （F10-75，走完回设置）；别的（订着的人第一次走、掌柜 / 帮助页里开的）→「开始记 · 进街区」。
    static func powerButton(router: AppRouter, center: SubscriptionCenter? = nil,
                            completedAt: Date? = StreetSettings.onboardingCompletedAt, lang: String = AppLanguage.current) -> String {
        if endsAtPaywall(center: center, completedAt: completedAt) { return OnboardingCopy.subscribeNextButton(lang: lang) }
        return router.onboardingReturnChannel != nil ? OnboardingCopy.replayDoneButton(lang: lang) : OnboardingCopy.finishButton(lang: lang)
    }

    /// 完成（订阅页收起 / 订着的人走完或跳过）/ 导入备份成功。
    static func finish(router: AppRouter, context: ModelContext, now: Date = StreetClock.now()) {
        try? ShopsEngine.seedIfEmpty(context: context)
        if StreetSettings.firstOpenAt == nil { StreetSettings.firstOpenAt = now }
        clearExample(router)
        router.finishOnboarding(now: now)
    }

    // MARK: - 22:00 收摊提醒

    /// 55 的开关：写设置 + `settingsChanged`（NotificationEngine 听到就重排 / 取消）；打开时要通知权限。
    static func setReminder(_ on: Bool, context: ModelContext) async {
        guard on != StreetSettings.closeReminderOn else { return }
        StreetSettings.closeReminderOn = on
        StreetEvents.post(.settingsChanged(key: StreetSettings.Key.closeReminderOn), context: context)
        if on { await askNotifications(context: context) }
    }

    /// 要权限；给了就让 E7 重排一次（没权限时排进去的那几条不一定会响）。
    static func askNotifications(context: ModelContext) async {
        guard !V7LaunchOptions.isMockupFixture else { return }
        guard await requestNotifications() else { return }
        StreetEvents.post(.settingsChanged(key: StreetSettings.Key.closeReminderOn), context: context)
    }

    // MARK: - 内部

    private static func clearExample(_ router: AppRouter) {
        if router.keeperText == OnboardingCopy.sayExample() { router.keeperText = "" }
    }
}
